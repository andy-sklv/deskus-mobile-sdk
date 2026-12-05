import XCTest
@testable import DeskusMessenger

/// Пакеты Engine.IO v4 / socket.io и слияние ленты разговора.
final class RealtimeTests: XCTestCase {
    func testOpenPacket() {
        guard case .open(let open)? = EngineIO.parse(#"0{"sid":"abc","upgrades":[],"pingInterval":25000,"pingTimeout":20000,"maxPayload":1000000}"#) else {
            return XCTFail("ждали open")
        }
        XCTAssertEqual(open, EngineIO.Open(sid: "abc", pingInterval: 25, pingTimeout: 20))
    }

    func testPingPongClose() {
        guard case .ping(let data)? = EngineIO.parse("2") else { return XCTFail("ждали ping") }
        XCTAssertEqual(data, "")
        guard case .ping("probe")? = EngineIO.parse("2probe") else { return XCTFail("ждали ping probe") }
        guard case .pong? = EngineIO.parse("3") else { return XCTFail("ждали pong") }
        guard case .close? = EngineIO.parse("1") else { return XCTFail("ждали close") }
        guard case .noop? = EngineIO.parse("6") else { return XCTFail("ждали noop") }
        XCTAssertNil(EngineIO.parse(""))
        XCTAssertNil(EngineIO.parse("9"))
        XCTAssertEqual(EngineIO.pong, "3")
    }

    func testConnectAndErrors() {
        guard case .message(.connect(let sid))? = EngineIO.parse(#"40{"sid":"s-1"}"#) else { return XCTFail("ждали connect") }
        XCTAssertEqual(sid, "s-1")
        guard case .message(.connectError(let message))? = EngineIO.parse(#"44{"message":"Unauthorized"}"#) else { return XCTFail("ждали connect_error") }
        XCTAssertEqual(message, "Unauthorized")
        guard case .message(.disconnect)? = EngineIO.parse("41") else { return XCTFail("ждали disconnect") }
    }

    func testEvents() {
        guard case .message(.event(let name, let payload, let ack))? = EngineIO.parse(#"42["operator.typing",{"active":true,"author":{"name":"Нейтрон","ai":true},"hold_ms":5000}]"#) else {
            return XCTFail("ждали событие")
        }
        XCTAssertEqual(name, "operator.typing")
        XCTAssertNil(ack)
        let body = payload as? [String: Any]
        XCTAssertEqual(body?["active"] as? Bool, true)
        XCTAssertEqual((body?["author"] as? [String: Any])?["name"] as? String, "Нейтрон")

        guard case .message(.event("ready", _, let ackId))? = EngineIO.parse(#"4213["ready",{"ok":true}]"#) else { return XCTFail("ждали событие с ack") }
        XCTAssertEqual(ackId, 13)

        guard case .message(.event("message.created", let empty, _))? = EngineIO.parse(#"42/widget,["message.created"]"#) else { return XCTFail("ждали событие в пространстве") }
        XCTAssertNil(empty)

        guard case .message(.event("x", _, _))? = EngineIO.parse(#"451-["x",{"_placeholder":true,"num":0}]"#) else { return XCTFail("ждали двоичное событие") }
        XCTAssertNil(EngineIO.parse("42not json"))
        XCTAssertNil(EngineIO.parse(#"42[1,2]"#))
    }

    func testConnectEncoding() throws {
        let text = EngineIO.connect(auth: ["widgetId": "w1", "sessionId": "s1"])
        XCTAssertTrue(text.hasPrefix("40{"))
        let json = try JSONSerialization.jsonObject(with: Data(text.dropFirst(2).utf8)) as? [String: String]
        XCTAssertEqual(json, ["widgetId": "w1", "sessionId": "s1"])
    }

    func testEndpoint() {
        XCTAssertEqual(EngineIO.endpoint(for: URL(string: "http://localhost:3002")!)?.absoluteString, "ws://localhost:3002/socket.io/?EIO=4&transport=websocket")
        XCTAssertEqual(EngineIO.endpoint(for: URL(string: "https://app.deskus.ru/")!)?.absoluteString, "wss://app.deskus.ru/socket.io/?EIO=4&transport=websocket")
        XCTAssertEqual(EngineIO.endpoint(for: URL(string: "https://rt.example/socket.io")!)?.absoluteString, "wss://rt.example/socket.io/?EIO=4&transport=websocket")
        XCTAssertNil(EngineIO.endpoint(for: URL(string: "ftp://x")!))
    }

    // MARK: Лента

    private func message(_ id: String, _ seconds: TimeInterval, from: DeskusMessage.Sender = .operator, deleted: Bool = false, text: String = "т") -> DeskusMessage {
        DeskusMessage(id: id, kind: .text, from: from, text: text, at: Date(timeIntervalSince1970: seconds), deleted: deleted)
    }

    func testMergeKeepsOrderPendingAndDeletes() {
        let start = ChatMerge.merge([], [message("b", 20), message("a", 10, from: .visitor)], readUpTo: nil)
        XCTAssertEqual(start.map(\.id), ["a", "b"])
        var pending = ChatItem(localId: "local-1", text: "ещё", attachments: [], quote: nil, at: Date(timeIntervalSince1970: 5))
        pending.status = .failed
        let merged = ChatMerge.merge(start + [pending], [message("c", 30), message("b", 20, text: "исправлено"), message("a", 10, deleted: true)], readUpTo: nil)
        XCTAssertEqual(merged.map(\.id), ["b", "c", "local-1"], "удалённое — прочь, неотправленное — в конце")
        XCTAssertEqual(merged.first?.text, "исправлено")
    }

    func testMergeEqualTimesKeepArrivalOrder() {
        let list = ChatMerge.merge([], [message("x", 10), message("y", 10), message("z", 10)], readUpTo: nil)
        XCTAssertEqual(list.map(\.id), ["x", "y", "z"])
    }

    func testReadUpToAndReaction() {
        let items = ChatMerge.merge([], [message("v1", 100, from: .visitor), message("v2", 200, from: .visitor)], readUpTo: Date(timeIntervalSince1970: 99.6))
        XCTAssertEqual(items.map(\.read), [true, false], "полсекунды запаса, как у виджета")
        let later = ChatMerge.applyReadUpTo(items, Date(timeIntervalSince1970: 200))
        XCTAssertEqual(later.map(\.read), [true, true])
        let reacted = ChatMerge.applyReaction(later, id: "v2", reaction: "👍")
        XCTAssertEqual(reacted.last?.reaction, "👍")
        XCTAssertNil(ChatMerge.applyReaction(reacted, id: "v2", reaction: nil).last?.reaction)
    }

    func testAutoReplyGoesAfterFirstVisitorMessage() {
        let items = ChatMerge.merge([], [message("o1", 5), message("v1", 10, from: .visitor), message("o2", 20)], readUpTo: nil)
        let auto = ChatItem(autoFor: "s1", at: Date(timeIntervalSince1970: 11), variant: .sent)
        let placed = ChatMerge.placeAuto(items, auto: auto)
        XCTAssertEqual(placed.map(\.id), ["o1", "v1", "auto-s1", "o2"])
        XCTAssertEqual(ChatMerge.placeAuto(placed, auto: auto).filter { $0.kind == .auto }.count, 1)
        XCTAssertEqual(ChatMerge.merge(placed, [], readUpTo: nil).map(\.id), ["o1", "v1", "o2"], "автоответ ставится заново после слияния")
    }
}
