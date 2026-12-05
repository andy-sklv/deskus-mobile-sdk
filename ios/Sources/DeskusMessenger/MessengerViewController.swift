import UIKit
import WebKit

/// Прежнее окно чата: виджет компании на весь экран в WKWebView (`renderer: .web`).
/// В нативном окне открывается только для звонка (`view: "call"`).
///
/// Виджет говорит со страницей сообщениями `postMessage` (как с сайтом). В
/// WebView родителя нет, поэтому мост ловит их в самой странице и пересылает
/// в приложение: `deskus-widget-state {open:false}` — пользователь закрыл чат.
/// Ссылки на другие сайты открываются в Safari, не внутри окна чата.
final class MessengerViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private let client: DeskusClient
    private let ticket: String?
    private let screen: String?
    private var webView: WKWebView!
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()
    private let retryButton = UIButton(type: .system)

    static let bridgeName = "deskus"
    static let bridgeScript = """
    (function () {
      if (window.__deskusBridge) return;
      window.__deskusBridge = true;
      window.addEventListener("message", function (event) {
        var data = event && event.data;
        if (!data || typeof data !== "object" || typeof data.type !== "string") return;
        if (data.type.indexOf("deskus-widget-") !== 0) return;
        try { window.webkit.messageHandlers.deskus.postMessage(JSON.stringify(data)); } catch (e) {}
      });
    })();
    """

    init(client: DeskusClient, ticket: String? = nil, view: String? = nil) {
        self.client = client
        self.ticket = ticket
        self.screen = view
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не поддерживается") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(WeakScriptHandler(self), name: Self.bridgeName)
        config.userContentController = controller

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.textColor = .secondaryLabel
        errorLabel.isHidden = true
        view.addSubview(errorLabel)

        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.setTitle("Повторить", for: .normal)
        retryButton.isHidden = true
        retryButton.addTarget(self, action: #selector(reload), for: .touchUpInside)
        view.addSubview(retryButton)

        let closeError = UIButton(type: .close)
        closeError.translatesAutoresizingMaskIntoConstraints = false
        closeError.addTarget(self, action: #selector(close), for: .touchUpInside)
        closeError.tag = 101
        closeError.isHidden = true
        view.addSubview(closeError)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -20),
            errorLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            errorLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            retryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 16),
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            closeError.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeError.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
        reload()
    }

    @objc private func reload() {
        showError(nil)
        spinner.startAnimating()
        Task { @MainActor in
            do {
                let request = try await client.messengerRequest(ticket: ticket, view: screen)
                webView.load(request)
            } catch {
                spinner.stopAnimating()
                showError("Не удалось открыть чат поддержки.\n\(error)")
            }
        }
    }

    private func showError(_ text: String?) {
        errorLabel.text = text
        errorLabel.isHidden = text == nil
        retryButton.isHidden = text == nil
        view.viewWithTag(101)?.isHidden = text == nil
        webView.isHidden = text != nil
    }

    @objc private func close() {
        dismiss(animated: true) { Deskus.refreshUnread() }
    }

    // MARK: Мост

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.bridgeName,
              let text = message.body as? String,
              let data = text.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = json["type"] as? String
        else { return }
        if type == "deskus-widget-state" {
            if let unread = json["unread"] as? Int { Deskus.publishUnreadOnMain(unread) }
            if json["open"] as? Bool == false { close() }
        }
    }

    // MARK: Навигация

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let own = url.host == Deskus.configuredHost?.host
        if own || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" {
            decisionHandler(.allow)
            return
        }
        // Чужие ссылки (статья на сайте, мессенджер) — в Safari или их приложении.
        if action.navigationType == .linkActivated || action.targetFrame == nil {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    /// target="_blank" — в Safari: новых окон у WebView нет.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if let http = response.response as? HTTPURLResponse, http.statusCode >= 400, response.isForMainFrame {
            decisionHandler(.cancel)
            spinner.stopAnimating()
            showError(http.statusCode == 401 ? "Сессия чата истекла — откройте чат ещё раз." : "Чат поддержки сейчас недоступен.")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimating()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimating()
        showError("Нет связи с поддержкой. Проверьте интернет.")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        spinner.stopAnimating()
        showError("Нет связи с поддержкой. Проверьте интернет.")
    }
}

/// WKUserContentController держит обработчик сильной ссылкой — без прослойки окно чата не освобождалось бы.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
