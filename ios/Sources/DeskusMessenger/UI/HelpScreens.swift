import SwiftUI
import WebKit

/// Поиск по статьям как у виджета: значимые слова запроса, совпала хотя бы половина, лучшие выше.
enum HelpSearch {
    private static let stopWords: Set<String> = Set("как что где мне для или это при про чем чём можно нужно надо если когда почему сколько какой какая какие ли вы вам нас наш ваш есть был".split(separator: " ").map(String.init))

    static func fold(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ё", with: "е") }

    static func match(_ articles: [DeskusArticleSummary], _ query: String) -> [DeskusArticleSummary] {
        let words = fold(query.trimmingCharacters(in: .whitespaces))
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { $0.count > 2 && !stopWords.contains($0) }
        guard !words.isEmpty else { return [] }
        let need = max(1, Int((Double(words.count) / 2).rounded(.up)))
        return articles
            .map { article -> (DeskusArticleSummary, Int) in
                let text = fold("\(article.title) \(article.summary)")
                let score = words.filter { word in text.contains(String(word.prefix(max(4, word.count - 2)))) }.count
                return (article, score)
            }
            .filter { $0.1 >= need }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// Вопрос для Нейтрона: три слова и больше или со знаком вопроса.
    static func isQuestion(_ q: String) -> Bool {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count >= 3 && (t.split(whereSeparator: \.isWhitespace).count >= 3 || t.hasSuffix("?"))
    }
}

/// «Помощь»: поиск (и ответ Нейтрона над ним), разделы, статьи раздела.
struct HelpScreen: View {
    /// Раздел базы знаний; nil — корень «Помощи».
    var sectionId: String?
    var pushed = false
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var query = ""
    @State private var asked: String?
    @State private var answer: (q: String, value: DeskusHelpAnswer?)?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let kb = session.kb
        let section = kb.sections.first { $0.id == sectionId }
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    if pushed || section != nil { BackButton(label: section != nil ? "К разделам" : "Назад") } else { Spacer().frame(width: 44) }
                    Text(section?.title ?? "Помощь").font(.headline).foregroundColor(palette.text).lineLimit(1).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                    CloseButton()
                }
                searchField
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 10)
            .background(palette.bg)
            .overlay(alignment: .bottom) { palette.border.frame(height: 1) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { content(kb: kb, section: section) }
                    .padding(.vertical, 8)
            }
        }
        .background(palette.bg.ignoresSafeArea())
        .task {
            if kb.status == .idle { await session.loadKb() }
        }
        .task(id: query) {
            // Вопрос Нейтрону — после паузы в печати.
            guard kb.base?.aiAnswers == true, HelpSearch.isQuestion(query) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled { ask(query) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(palette.muted).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(session.kb.base?.aiAnswers == true ? "Спросите или найдите статью" : "Поиск по статьям").foregroundColor(palette.subtle))
                .foregroundColor(palette.text)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { if session.kb.base?.aiAnswers == true, query.trimmingCharacters(in: .whitespaces).count >= 3 { ask(query) } }
                .accessibilityLabel("Поиск по статьям")
            if !query.isEmpty {
                IconButton(systemName: "xmark.circle.fill", label: "Очистить поиск", color: palette.subtle, size: 16) { query = "" }
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 42)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.canvas))
        .padding(.horizontal, 10)
    }

    private func ask(_ q: String) {
        let question = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asked != question else { return }
        asked = question
        Task {
            let value = try? await session.chat.askHelp(question)
            if asked == question { answer = (question, value ?? nil) }
        }
    }

    @ViewBuilder
    private func content(kb: KbState, section: DeskusKnowledgeSection?) -> some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        if kb.status == .loading || kb.status == .idle {
            VStack(alignment: .leading, spacing: 14) {
                SkeletonLine(width: 230)
                SkeletonLine(width: 180)
                SkeletonLine(width: 200)
            }
            .padding(20)
        } else if kb.status == .unavailable || kb.articles.isEmpty {
            EmptyNote(systemImage: "book", title: "Статей пока нет", text: "Напишите нам — ответим на ваш вопрос.", actionTitle: session.canWrite ? "Написать нам" : nil) {
                session.openConversation(nil)
            }
        } else if !words.isEmpty {
            let results = HelpSearch.match(kb.articles, words)
            answerCard
            if !results.isEmpty {
                Text("\(results.count) \(DeskusFormat.plural(results.count, "статья", "статьи", "статей"))".uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundColor(palette.muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                ForEach(results) { ArticleRow(article: $0) }
            } else if !showsAnswer {
                EmptyNote(systemImage: "magnifyingglass", title: "Ничего не найдено", text: "Попробуйте другие слова\(session.canWrite ? " или напишите нам — поможем разобраться" : "").", actionTitle: session.canWrite ? "Написать нам" : nil) {
                    session.openConversation(nil)
                }
            }
        } else if let section {
            ForEach(kb.articles.filter { section.id == "none" ? $0.sectionId == nil : $0.sectionId == section.id }) { ArticleRow(article: $0) }
        } else if !kb.sections.isEmpty {
            ForEach(kb.sections) { s in
                Button {
                    session.navigator?.showHelpSection(s.id)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: SectionIcon.symbol(s.icon))
                            .foregroundColor(palette.ink)
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.primarySoft))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                            Text("\(s.description.isEmpty ? "" : "\(s.description) · ")\(s.count) \(DeskusFormat.plural(s.count, "статья", "статьи", "статей"))")
                                .font(.caption).foregroundColor(palette.muted).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(palette.subtle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        } else {
            ForEach(kb.articles) { ArticleRow(article: $0) }
        }
    }

    private var showsAnswer: Bool {
        guard let asked, asked == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        if let answer, answer.q == asked { return answer.value != nil }
        return true
    }

    @ViewBuilder
    private var answerCard: some View {
        if showsAnswer, let asked {
            VStack(alignment: .leading, spacing: 8) {
                Label(answer?.q == asked ? "Ответ" : "Готовим ответ по статьям…", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(palette.ink)
                if let value = answer?.value, answer?.q == asked {
                    Text(RichText.attributed(value.text, markdown: true, linkColor: palette.ink))
                        .font(.subheadline)
                        .foregroundColor(palette.text)
                    ForEach(Array(value.sources.enumerated()), id: \.offset) { _, source in
                        Button {
                            if let url = source.url { session.navigator?.open(url) } else { session.navigator?.showArticle(source.articleId) }
                        } label: {
                            HStack {
                                Text(source.heading.map { "\(source.title) › \($0)" } ?? source.title).font(.footnote).lineLimit(1)
                                Spacer()
                                Image(systemName: source.url == nil ? "chevron.right" : "arrow.up.right.square").font(.caption)
                            }
                            .foregroundColor(palette.ink)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.bg))
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Ответ ИИ по статьям справки").font(.caption2).foregroundColor(palette.subtle)
                } else {
                    SkeletonLine(width: 240)
                    SkeletonLine(width: 170)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.primarySoft))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .accessibilityElement(children: .contain)
        }
    }
}

struct ArticleRow: View {
    let article: DeskusArticleSummary
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            session.navigator?.showArticle(article.id)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(article.title).font(.subheadline.weight(.semibold)).foregroundColor(palette.text).multilineTextAlignment(.leading)
                    if !article.summary.isEmpty {
                        Text(article.summary).font(.caption).foregroundColor(palette.muted).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(palette.subtle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Статья: заголовок, дата, тело (HTML в WKWebView в цветах темы), «Статья помогла?».
struct ArticleScreen: View {
    let articleId: String
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var article: DeskusArticle?
    @State private var failed = false
    @State private var bodyHeight: CGFloat = 40

    var body: some View {
        let listed = session.kb.articles.first { $0.id == articleId }
        let sectionTitle = article?.sectionTitle ?? session.kb.sections.first { $0.id == listed?.sectionId }?.title ?? "Помощь"
        VStack(spacing: 0) {
            ScreenHeader(title: sectionTitle, leading: { BackButton() }, trailing: { CloseButton() })
            ScrollView {
                if let article {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(article.title).font(.title2.weight(.bold)).foregroundColor(palette.text).accessibilityAddTraits(.isHeader)
                        Text([DeskusFormat.updated(article.updatedAt), "\(article.minutes) мин чтения"].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundColor(palette.muted)
                        if !article.summary.isEmpty {
                            Text(article.summary).font(.body).foregroundColor(palette.text)
                        }
                        ArticleBodyView(html: article.bodyHTML, palette: palette.source, height: $bodyHeight) { url in
                            session.navigator?.open(url)
                        }
                        .frame(height: bodyHeight)
                        feedback(article)
                        if session.canWrite {
                            CardButton(title: "Не нашли ответ?", sub: { Text("Напишите нам — поможем разобраться") }, accessory: { CardIcon(systemName: "paperplane.fill") }) {
                                session.openConversation(nil)
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(20)
                } else if failed {
                    EmptyNote(systemImage: "doc.text", title: "Статья недоступна", text: "Возможно, её сняли с публикации.")
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        SkeletonLine(width: 260, height: 20)
                        SkeletonLine(width: 140)
                        SkeletonLine()
                        SkeletonLine()
                        SkeletonLine(width: 220)
                    }
                    .padding(20)
                }
            }
        }
        .background(palette.bg.ignoresSafeArea())
        .task {
            guard article == nil else { return }
            do {
                article = try await session.chat.article(id: articleId)
                await session.chat.articleViewed(id: articleId)
            } catch {
                failed = true
            }
        }
    }

    @ViewBuilder
    private func feedback(_ article: DeskusArticle) -> some View {
        HStack(spacing: 10) {
            if let vote = session.kb.votes[article.id] {
                Text(vote ? "Спасибо за отзыв!" : "Спасибо! Передадим авторам — статью доработаем.").foregroundColor(palette.muted)
            } else {
                Text("Статья помогла?").foregroundColor(palette.text)
                Spacer()
                voteButton("👍", "Да, помогла") { session.vote(article.id, helpful: true) }
                voteButton("👎", "Нет, не помогла") { session.vote(article.id, helpful: false) }
            }
        }
        .font(.subheadline)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.canvas))
        .accessibilityElement(children: .contain)
    }

    private func voteButton(_ emoji: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(emoji).font(.title3).frame(width: 44, height: 40).background(RoundedRectangle(cornerRadius: 10).fill(palette.bg))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// Тело статьи — HTML в WKWebView в цветах темы и с системным размером текста.
/// Высота подстраивается под содержимое, ссылки открываются снаружи.
struct ArticleBodyView: UIViewRepresentable {
    let html: String
    let palette: DeskusPalette
    @Binding var height: CGFloat
    let openLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.add(WeakMessageHandler(context.coordinator), name: "height")
        config.userContentController = controller
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        let page = document
        guard context.coordinator.loaded != page else { return }
        context.coordinator.loaded = page
        view.loadHTMLString(page, baseURL: Deskus.configuredHost)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "height")
    }

    private var document: String {
        """
        <!doctype html><html lang="ru"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
        :root { color-scheme: light dark; }
        html, body { margin: 0; padding: 0; background: transparent; }
        body { font: -apple-system-body; color: \(palette.text); line-height: 1.5; overflow-wrap: anywhere; -webkit-text-size-adjust: 100%; }
        a { color: \(palette.ink); }
        h1, h2, h3, h4 { line-height: 1.25; margin: 1.1em 0 0.4em; }
        p, ul, ol { margin: 0.6em 0; }
        img, video { max-width: 100%; height: auto; border-radius: 10px; }
        figure { margin: 1em 0; } figcaption { font: -apple-system-footnote; color: \(palette.muted); margin-top: 4px; }
        pre, code { font-family: ui-monospace, Menlo, monospace; background: \(palette.bubble); border-radius: 6px; }
        code { padding: 1px 4px; } pre { padding: 10px; overflow-x: auto; }
        blockquote { margin: 0.8em 0; padding: 4px 12px; border-left: 3px solid \(palette.border); color: \(palette.muted); }
        table { border-collapse: collapse; width: 100%; display: block; overflow-x: auto; }
        td, th { border: 1px solid \(palette.border); padding: 6px 8px; }
        hr { border: 0; border-top: 1px solid \(palette.border); }
        .video { position: relative; padding-top: 56.25%; margin: 1em 0; }
        .video iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; border-radius: 10px; }
        a.button { display: inline-block; padding: 10px 16px; border-radius: 10px; background: \(palette.primary); color: \(palette.onPrimary); text-decoration: none; font-weight: 600; }
        </style></head><body>\(html)
        <script>
        (function(){
          function send(){ try { window.webkit.messageHandlers.height.postMessage(document.documentElement.scrollHeight); } catch(e){} }
          window.addEventListener('load', send);
          new ResizeObserver(send).observe(document.body);
          document.querySelectorAll('img').forEach(function(i){ i.addEventListener('load', send); });
          send();
        })();
        </script></body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ArticleBodyView
        var loaded: String?

        init(_ parent: ArticleBodyView) { self.parent = parent }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let value = message.body as? Double ?? (message.body as? Int).map(Double.init) else { return }
            let height = max(20, CGFloat(value))
            DispatchQueue.main.async {
                if abs(self.parent.height - height) > 1 { self.parent.height = height }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                decisionHandler(.cancel)
                parent.openLink(url)
                return
            }
            decisionHandler(.allow)
        }
    }
}

/// WKUserContentController держит обработчик сильной ссылкой.
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
