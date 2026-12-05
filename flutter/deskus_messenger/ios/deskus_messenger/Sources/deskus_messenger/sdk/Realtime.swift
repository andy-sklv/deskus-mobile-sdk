import Foundation

/// Пакеты Engine.IO v4 и socket.io v5 — ровно то, что нужно живым событиям
/// чата, без сторонних библиотек.
///
/// Engine.IO: `0{…}` — открыт (sid, pingInterval, pingTimeout), `1` — закрыт,
/// `2` — ping (ответ `3`), `4…` — сообщение socket.io.
/// socket.io: `0{…}` — подключился к пространству, `1` — отключён,
/// `2[имя, данные]` — событие, `4{…}` — отказ в подключении.
enum EngineIO {
    struct Open: Equatable {
        let sid: String
        let pingInterval: TimeInterval
        let pingTimeout: TimeInterval
    }

    enum Packet {
        case open(Open)
        case close
        case ping(String)
        case pong(String)
        case message(SocketIO.Packet)
        case upgrade
        case noop
    }

    static func parse(_ text: String) -> Packet? {
        guard let first = text.first else { return nil }
        let rest = String(text.dropFirst())
        switch first {
        case "0":
            guard let json = jsonObject(rest) as? JSON else { return nil }
            let interval = (J.double(json["pingInterval"]) ?? 25000) / 1000
            let timeout = (J.double(json["pingTimeout"]) ?? 20000) / 1000
            return .open(Open(sid: J.string(json["sid"]), pingInterval: interval, pingTimeout: timeout))
        case "1": return .close
        case "2": return .ping(rest)
        case "3": return .pong(rest)
        case "4": return SocketIO.parse(rest).map(Packet.message)
        case "5": return .upgrade
        case "6": return .noop
        default: return nil
        }
    }

    /// Подключение к пространству `/` с данными `auth`: `40{…}`.
    static func connect(auth: JSON) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: auth)) ?? Data("{}".utf8)
        return "40" + (String(data: data, encoding: .utf8) ?? "{}")
    }

    static let pong = "3"

    static func jsonObject(_ text: String) -> Any? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Адрес websocket для socket.io: http(s) → ws(s), путь `/socket.io/`.
    static func endpoint(for base: URL) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        switch components.scheme?.lowercased() {
        case "https", "wss": components.scheme = "wss"
        case "http", "ws": components.scheme = "ws"
        default: return nil
        }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/socket.io") { path += "/socket.io" }
        components.path = path + "/"
        components.queryItems = [URLQueryItem(name: "EIO", value: "4"), URLQueryItem(name: "transport", value: "websocket")]
        components.fragment = nil
        return components.url
    }
}

enum SocketIO {
    enum Packet {
        case connect(sid: String?)
        case disconnect
        case event(name: String, payload: Any?, ackId: Int?)
        case ack(id: Int)
        case connectError(message: String)
    }

    static func parse(_ text: String) -> Packet? {
        guard let typeChar = text.first, let type = Int(String(typeChar)) else { return nil }
        var rest = Substring(text.dropFirst())
        // Двоичные пакеты (5, 6): «число вложений-» — вложений чат не шлёт, пропускаем счётчик.
        if type == 5 || type == 6, let dash = rest.firstIndex(of: "-") {
            rest = rest[rest.index(after: dash)...]
        }
        // Пространство: «/имя,» — у чата только «/».
        if rest.first == "/" {
            if let comma = rest.firstIndex(of: ",") {
                rest = rest[rest.index(after: comma)...]
            } else {
                rest = ""
            }
        }
        var digits = ""
        while let c = rest.first, c.isASCII, c.isNumber {
            digits.append(c)
            rest = rest.dropFirst()
        }
        let ackId = Int(digits)
        let payload = EngineIO.jsonObject(String(rest))
        switch type {
        case 0:
            return .connect(sid: J.str((payload as? JSON)?["sid"]))
        case 1:
            return .disconnect
        case 2, 5:
            guard let array = payload as? [Any], let name = array.first as? String else { return nil }
            return .event(name: name, payload: array.count > 1 ? array[1] : nil, ackId: ackId)
        case 3, 6:
            return ackId.map { .ack(id: $0) }
        case 4:
            let message = (payload as? JSON).flatMap { J.str($0["message"]) } ?? (payload as? String) ?? "connect_error"
            return .connectError(message: message)
        default:
            return nil
        }
    }
}

/// Минимальный клиент socket.io поверх URLSessionWebSocketTask: подключение с
/// `auth`, ответы на ping, события, переподключение с паузой. Всё — на главном потоке.
@MainActor
final class DeskusSocket {
    /// Событие сервера: имя и данные (словарь, массив, строка или nil).
    var onEvent: ((String, Any?) -> Void)?
    /// Подключились к пространству (true) или связь пропала (false).
    var onConnection: ((Bool) -> Void)?

    private let endpoint: URL
    private let auth: JSON
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var generation = 0
    private var attempt = 0
    private var stopped = true
    private(set) var connected = false
    private var watchdog: DispatchWorkItem?
    private var reconnect: DispatchWorkItem?
    private var pingWindow: TimeInterval = 45

    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    init?(baseURL: URL, auth: JSON) {
        guard let endpoint = EngineIO.endpoint(for: baseURL) else { return nil }
        self.endpoint = endpoint
        self.auth = auth
        self.session = Self.sharedSession
    }

    func connect() {
        guard stopped else { return }
        stopped = false
        open()
    }

    func disconnect() {
        stopped = true
        reconnect?.cancel()
        watchdog?.cancel()
        generation += 1
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        setConnected(false)
    }

    private func open() {
        guard !stopped else { return }
        generation += 1
        let gen = generation
        var request = URLRequest(url: endpoint)
        request.setValue(DeskusClient.sdkHeader, forHTTPHeaderField: "X-Deskus-SDK")
        let task = session.webSocketTask(with: request)
        self.task = task
        task.resume()
        arm(after: 20, gen: gen)
        receive(task, gen: gen)
    }

    private func receive(_ task: URLSessionWebSocketTask, gen: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text): self.handle(text, gen: gen)
                    case .data(let data): if let text = String(data: data, encoding: .utf8) { self.handle(text, gen: gen) }
                    @unknown default: break
                    }
                    if gen == self.generation, let current = self.task { self.receive(current, gen: gen) }
                case .failure:
                    self.dropped()
                }
            }
        }
    }

    private func handle(_ text: String, gen: Int) {
        guard let packet = EngineIO.parse(text) else { return }
        switch packet {
        case .open(let open):
            pingWindow = open.pingInterval + open.pingTimeout
            send(EngineIO.connect(auth: auth))
            arm(after: pingWindow, gen: gen)
        case .ping:
            send(EngineIO.pong)
            arm(after: pingWindow, gen: gen)
        case .close:
            dropped()
        case .message(let inner):
            switch inner {
            case .connect:
                attempt = 0
                setConnected(true)
            case .connectError:
                // Разговора ещё нет на сервере или сессию не узнали — повторим попозже.
                attempt = max(attempt, 3)
                dropped()
            case .disconnect:
                dropped()
            case .event(let name, let payload, _):
                onEvent?(name, payload)
            case .ack:
                break
            }
        case .pong, .upgrade, .noop:
            break
        }
    }

    private func send(_ text: String) {
        task?.send(.string(text)) { _ in }
    }

    /// Нет ping дольше положенного — связь мёртвая, переподключаемся.
    private func arm(after seconds: TimeInterval, gen: Int) {
        watchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, gen == self.generation else { return }
            self.dropped()
        }
        watchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 1, execute: item)
    }

    private func dropped() {
        watchdog?.cancel()
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        setConnected(false)
        guard !stopped else { return }
        attempt += 1
        let delay = min(30, 0.5 * pow(2, Double(min(attempt, 6))))
        reconnect?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.open() }
        reconnect = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func setConnected(_ value: Bool) {
        guard connected != value else { return }
        connected = value
        onConnection?(value)
    }
}
