import Combine
import SafariServices
import SwiftUI
import UIKit

/// Экран окна в UIHostingController: свой стиль строки состояния (на главной — по цвету шапки).
final class ScreenHostingController<Content: View>: UIHostingController<Content> {
    var statusBarStyle: () -> UIStatusBarStyle = { .default }
    override var preferredStatusBarStyle: UIStatusBarStyle { statusBarStyle() }
}

/// Навигация без системной полосы (шапки рисуют экраны), но со свайпом «назад».
final class DeskusNavigationController: UINavigationController, UIGestureRecognizerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }

    override var childForStatusBarStyle: UIViewController? { topViewController }
}

/// Нативное окно чата: «Только чат» (разговор или список разговоров, без вкладок)
/// или «Чат с разделами» (нижние вкладки в порядке разделов). Цвета — палитры
/// приложения, тема — как в системе или своя, перекрашивается на лету.
@MainActor
final class NativeMessengerController: UIViewController, MessengerNavigator {
    /// Открытое сейчас окно (одно на приложение).
    static weak var current: NativeMessengerController?

    let session: MessengerSession
    private let ticket: String?
    private var tabs: UITabBarController?
    private var navs: [DeskusAppearance.Section: DeskusNavigationController] = [:]
    private var single: DeskusNavigationController?
    private var loadingHost: UIViewController?
    private var structure: String?
    private var bag = Set<AnyCancellable>()
    private let toastView = ToastView()
    private let picker = AttachmentPicker()

    init(client: DeskusClient, ticket: String?, appearance: DeskusAppearance?) {
        self.session = MessengerSession(client: client, chat: Deskus.chat, presentAppearance: appearance)
        self.ticket = ticket
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalPresentationCapturesStatusBarAppearance = true
        session.navigator = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не поддерживается") }

    override var childForStatusBarStyle: UIViewController? { tabs?.selectedViewController ?? single ?? loadingHost }

    override func viewDidLoad() {
        super.viewDidLoad()
        Self.current = self
        view.accessibilityViewIsModal = true
        showLoading()
        toastView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastView)
        NSLayoutConstraint.activate([
            toastView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -72),
            toastView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
        ])
        session.theme.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyTheme() } }
            .store(in: &bag)
        session.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.sessionChanged() } }
            .store(in: &bag)
        applyTheme()
        Task {
            await session.load()
            sessionChanged()
            if let ticket { await session.openTicket(ticket) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        session.startTimers()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            session.shutdown()
            Deskus.refreshUnread()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle { applyTheme() }
    }

    // MARK: Сборка окна

    private func host<V: View>(_ content: V, lightStatusOnPrimary: Bool = false) -> UIViewController {
        let controller = ScreenHostingController(rootView: Themed(session: session) { content })
        controller.view.backgroundColor = .clear
        if lightStatusOnPrimary {
            controller.statusBarStyle = { [weak self] in
                guard let self else { return .default }
                return self.session.theme.palette(for: self.traitCollection).onPrimary == "#FFFFFF" ? .lightContent : .darkContent
            }
        }
        return controller
    }

    private func showLoading() {
        let loading = host(LoadingScreen())
        install(loading)
        loadingHost = loading
    }

    private func install(_ child: UIViewController) {
        for old in children where old !== child {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(child)
        child.view.frame = view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(child.view, at: 0)
        child.didMove(toParent: self)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func sessionChanged() {
        guard session.state == .ready else {
            if case .failed = session.state, loadingHost == nil { showLoading() }
            return
        }
        let key = "\(session.mode.rawValue):\(session.sections.map(\.rawValue).joined(separator: ","))"
        if key != structure {
            structure = key
            build()
        }
        updateBadge()
    }

    private func build() {
        loadingHost = nil
        navs = [:]
        tabs = nil
        single = nil
        switch session.mode {
        case .sections:
            let tabBar = UITabBarController()
            var controllers: [UIViewController] = []
            for section in session.sections {
                let nav = DeskusNavigationController(rootViewController: rootScreen(for: section))
                nav.tabBarItem = UITabBarItem(title: section.title, image: UIImage(systemName: Self.icon(section)), selectedImage: UIImage(systemName: Self.icon(section, selected: true)))
                nav.tabBarItem.accessibilityLabel = section.title
                navs[section] = nav
                controllers.append(nav)
            }
            tabBar.viewControllers = controllers
            tabs = tabBar
            install(tabBar)
        case .chat:
            let nav = DeskusNavigationController(rootViewController: chatModeRoot())
            single = nav
            install(nav)
        }
        applyTheme()
    }

    private func rootScreen(for section: DeskusAppearance.Section) -> UIViewController {
        switch section {
        case .home: return host(HomeScreen(), lightStatusOnPrimary: true)
        case .messages: return host(MessagesScreen())
        case .help: return host(HelpScreen())
        case .contacts: return host(ContactsScreen())
        }
    }

    /// «Только чат»: разговоров нет — новый, один — он, несколько — список.
    private func chatModeRoot() -> UIViewController {
        if session.rows.count > 1 { return host(MessagesScreen()) }
        let model = session.thread(for: session.rows.first?.id)
        if model.convId == nil, model.prechat == .none { model.prechat = session.prechatForNew() }
        return host(ChatScreen(model: model, isRoot: true))
    }

    private static func icon(_ section: DeskusAppearance.Section, selected: Bool = false) -> String {
        switch section {
        case .home: return selected ? "house.fill" : "house"
        case .messages: return selected ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right"
        case .help: return selected ? "questionmark.circle.fill" : "questionmark.circle"
        case .contacts: return selected ? "person.crop.circle.fill" : "person.crop.circle"
        }
    }

    // MARK: Цвета

    private func applyTheme() {
        overrideUserInterfaceStyle = session.theme.interfaceStyle
        let palette = session.theme.palette(for: traitCollection)
        let bg = ColorMath.uiColor(palette.background)
        view.backgroundColor = bg
        if let tabs {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = bg
            appearance.shadowColor = ColorMath.uiColor(palette.border)
            let normal = ColorMath.uiColor(palette.subtle)
            let selected = ColorMath.uiColor(palette.ink)
            for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
                layout.normal.iconColor = normal
                layout.normal.titleTextAttributes = [.foregroundColor: normal]
                layout.selected.iconColor = selected
                layout.selected.titleTextAttributes = [.foregroundColor: selected]
                layout.normal.badgeBackgroundColor = ColorMath.uiColor("#E5484D")
            }
            tabs.tabBar.standardAppearance = appearance
            tabs.tabBar.scrollEdgeAppearance = appearance
            tabs.tabBar.tintColor = selected
        }
        for nav in Array(navs.values) + [single].compactMap({ $0 }) {
            nav.view.backgroundColor = bg
        }
        setNeedsStatusBarAppearanceUpdate()
    }

    private func updateBadge() {
        guard let nav = navs[.messages] else { return }
        let count = session.unreadTotal
        nav.tabBarItem.badgeValue = count > 0 ? (count > 9 ? "9+" : "\(count)") : nil
        nav.tabBarItem.accessibilityValue = count > 0 ? "непрочитанных: \(count)" : nil
    }

    private var currentNav: UINavigationController? {
        (tabs?.selectedViewController as? UINavigationController) ?? single
    }

    private func push(_ controller: UIViewController, hideTabs: Bool = true) {
        controller.hidesBottomBarWhenPushed = hideTabs
        currentNav?.pushViewController(controller, animated: true)
    }

    // MARK: MessengerNavigator

    func showChat(_ model: ChatThreadModel) {
        guard let nav = currentNav else { return }
        // Этот разговор уже на экране.
        if let top = nav.topViewController as? ScreenHostingController<Themed<ChatScreen>>, top.rootView.content.model === model { return }
        push(host(ChatScreen(model: model)))
    }

    func showArticle(_ id: String) { push(host(ArticleScreen(articleId: id))) }

    func showHelpSection(_ id: String) { push(host(HelpScreen(sectionId: id, pushed: true))) }

    func showSection(_ section: DeskusAppearance.Section) {
        if let tabs, let nav = navs[section], let index = tabs.viewControllers?.firstIndex(of: nav) {
            nav.popToRootViewController(animated: false)
            tabs.selectedIndex = index
            return
        }
        switch section {
        case .home: push(host(HomeScreen(), lightStatusOnPrimary: true))
        case .messages: push(host(MessagesScreen(pushed: true)))
        case .help: push(host(HelpScreen(pushed: true)))
        case .contacts: push(host(ContactsScreen(pushed: true)))
        }
    }

    func showConversationList() {
        if tabs != nil {
            showSection(.messages)
            return
        }
        guard let nav = single else { return }
        if nav.viewControllers.first is ScreenHostingController<Themed<MessagesScreen>> {
            nav.popToRootViewController(animated: true)
        } else {
            // Корнем был разговор: под него кладём список и возвращаемся к нему.
            let list = host(MessagesScreen())
            nav.setViewControllers([list] + nav.viewControllers.suffix(1), animated: false)
            nav.popToRootViewController(animated: true)
        }
    }

    func back() { currentNav?.popViewController(animated: true) }

    func close() { dismiss(animated: true) }

    func openCall() {
        let call = MessengerViewController(client: session.client, ticket: nil, view: "call")
        present(call, animated: true)
    }

    func open(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        #if targetEnvironment(macCatalyst)
        // На Mac ссылки — в браузере по умолчанию.
        UIApplication.shared.open(url)
        #else
        if scheme == "http" || scheme == "https" {
            let safari = SFSafariViewController(url: url)
            safari.preferredControlTintColor = ColorMath.uiColor(session.theme.palette(for: traitCollection).ink)
            present(safari, animated: true)
        } else {
            UIApplication.shared.open(url)
        }
        #endif
    }

    func showImage(_ url: URL, title: String) { present(ImageViewerController(url: url, title: title), animated: true) }

    func share(_ items: [Any]) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }

    func pickPhoto(_ done: @escaping (PickedFile?) -> Void) { picker.pickPhoto(from: self, done) }

    func pickFile(_ done: @escaping (PickedFile?) -> Void) { picker.pickFile(from: self, done) }

    func showToast(_ text: String) {
        let palette = session.theme.palette(for: traitCollection)
        toastView.show(text, background: ColorMath.uiColor(palette.text), foreground: ColorMath.uiColor(palette.background))
        view.bringSubviewToFront(toastView)
    }

    /// Пуш об ответе, когда окно уже открыто: сразу этот разговор.
    func openTicket(_ ticket: String?) {
        Task { await session.openTicket(ticket) }
    }
}

/// Короткая подсказка снизу: «Номер скопирован», «Оценка не ушла…».
final class ToastView: UIView {
    private let label = UILabel()
    private var hideWork: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        alpha = 0
        isUserInteractionEnabled = false
        layer.cornerRadius = 18
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = UIFont.preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не поддерживается") }

    func show(_ text: String, background: UIColor, foreground: UIColor) {
        label.text = text
        label.textColor = foreground
        backgroundColor = background.withAlphaComponent(0.92)
        hideWork?.cancel()
        UIView.animate(withDuration: 0.2) { self.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: text)
        let work = DispatchWorkItem { [weak self] in UIView.animate(withDuration: 0.25) { self?.alpha = 0 } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }
}

/// Пока окно не загрузилось: индикатор; не вышло — текст и «Повторить».
struct LoadingScreen: View {
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Spacer()
                CloseButton()
            }
            .padding(.horizontal, 6)
            Spacer()
            switch session.state {
            case .failed(let message):
                Image(systemName: "wifi.exclamationmark").font(.system(size: 34, weight: .light)).foregroundColor(palette.subtle)
                Text(message).font(.body).foregroundColor(palette.muted).multilineTextAlignment(.center).padding(.horizontal, 32)
                PrimaryButton(title: "Повторить", full: false) { Task { await session.load() } }
            default:
                ProgressView().accessibilityLabel("Открываем чат поддержки")
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg.ignoresSafeArea())
    }
}
