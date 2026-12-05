import SwiftUI
import UIKit

/// Поле ввода: растущий текст, вложения (фото из галереи и файлы), цитата, «Отправить».
struct Composer: View {
    @ObservedObject var model: ChatThreadModel
    @Binding var replyTo: (id: String?, author: String, text: String)?
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var text = ""
    @State private var height: CGFloat = 36
    @State private var attachments: [DeskusAttachment] = []
    @State private var uploading = false
    @State private var focusToken = 0

    private static let limit = 500

    var body: some View {
        let locked = (model.prechat == .form && session.settings?.effectiveAskContacts == .before) || model.prechat == .consent
        let canSend = !locked && !uploading && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
        VStack(alignment: .leading, spacing: 8) {
            if let quote = replyTo {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left").foregroundColor(palette.ink)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(quote.author).font(.caption.weight(.semibold)).foregroundColor(palette.text)
                        Text(quote.text).font(.caption).foregroundColor(palette.muted).lineLimit(1)
                    }
                    Spacer()
                    IconButton(systemName: "xmark", label: "Отменить ответ", color: palette.muted, size: 13) { replyTo = nil }
                        .frame(width: 32, height: 32)
                }
                .padding(.leading, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.canvas))
            }
            ForEach(Array(attachments.enumerated()), id: \.offset) { index, attachment in
                HStack(spacing: 10) {
                    Group {
                        if attachment.kind != .file, let url = attachment.url {
                            RemoteImage(url: url) { palette.bubble }
                        } else {
                            ZStack { palette.bubble; Image(systemName: "doc").foregroundColor(palette.muted) }
                        }
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(attachment.name).font(.footnote.weight(.semibold)).foregroundColor(palette.text).lineLimit(1)
                        Text("\(attachment.size.map { "\($0) · " } ?? "")отправится вместе с сообщением").font(.caption2).foregroundColor(palette.muted)
                    }
                    Spacer()
                    IconButton(systemName: "xmark", label: "Убрать вложение", color: palette.muted, size: 13) {
                        attachments.remove(at: index)
                    }
                    .frame(width: 32, height: 32)
                }
                .padding(.leading, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.canvas))
            }
            if uploading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Загружаем файл…").font(.footnote).foregroundColor(palette.muted)
                }
                .accessibilityElement(children: .combine)
            }
            if text.count > 400 {
                Text("\(text.count)/\(Self.limit)").font(.caption2).foregroundColor(palette.subtle).frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(alignment: .bottom, spacing: 4) {
                Menu {
                    Button { pick(photo: true) } label: { Label("Фото из галереи", systemImage: "photo.on.rectangle") }
                    Button { pick(photo: false) } label: { Label("Файл", systemImage: "doc") }
                } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(locked || uploading || attachments.count >= 5 ? palette.subtle : palette.muted)
                        .frame(width: 40, height: 40)
                }
                .disabled(locked || uploading || attachments.count >= 5)
                .accessibilityLabel("Прикрепить файл")
                .accessibilityHint("До \(session.config?.runtime.uploadMaxMb ?? 20) МБ")
                GrowingTextView(
                    text: $text,
                    height: $height,
                    placeholder: locked ? (model.prechat == .consent ? "Сначала отметьте согласие выше" : "Сначала заполните поля выше") : "Напишите сообщение…",
                    editable: !locked,
                    textColor: UIColor(palette.text),
                    placeholderColor: UIColor(palette.subtle),
                    tint: UIColor(palette.ink),
                    limit: Self.limit,
                    focusToken: focusToken
                )
                .frame(height: height)
                .onChange(of: text) { model.draftChanged($0) }
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(canSend ? palette.onPrimary : palette.subtle)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(canSend ? palette.primary : palette.bubble))
                }
                .buttonStyle(PressStyle())
                .disabled(!canSend)
                .padding(.bottom, 2)
                .accessibilityLabel("Отправить")
            }
            .padding(.leading, 2)
            .padding(.trailing, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(palette.border, lineWidth: 1))
            .opacity(locked ? 0.6 : 1)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(palette.bg)
        .overlay(alignment: .top) { palette.border.frame(height: 1) }
        .onChange(of: replyTo?.text) { value in if value != nil { focusToken += 1 } }
    }

    private func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || !attachments.isEmpty else { return }
        model.send(text: body, attachments: attachments, quote: replyTo)
        text = ""
        attachments = []
        replyTo = nil
        model.draftChanged("")
    }

    private func pick(photo: Bool) {
        let done: (PickedFile?) -> Void = { file in
            guard let file else { return }
            uploading = true
            Task {
                defer { uploading = false }
                do {
                    let attachment = try await session.chat.upload(data: file.data, fileName: file.name, mimeType: file.mimeType)
                    if attachments.count < 5 { attachments.append(attachment) }
                } catch let error as DeskusError {
                    session.toast(error.userMessage)
                } catch {
                    session.toast("Файл не загрузился — попробуйте ещё раз")
                }
            }
        }
        if photo { session.navigator?.pickPhoto(done) } else { session.navigator?.pickFile(done) }
    }
}

/// Многострочное поле, растущее до пяти строк, с подсказкой и системным размером текста.
struct GrowingTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let placeholder: String
    let editable: Bool
    let textColor: UIColor
    let placeholderColor: UIColor
    let tint: UIColor
    let limit: Int
    let focusToken: Int
    var accessibilityLabel = "Сообщение"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 9, left: 4, bottom: 9, right: 4)
        view.isScrollEnabled = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.accessibilityLabel = accessibilityLabel
        let label = UILabel()
        label.font = UIFont.preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isAccessibilityElement = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 9),
            label.topAnchor.constraint(equalTo: view.topAnchor, constant: 9),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -18),
        ])
        context.coordinator.placeholder = label
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        view.textColor = textColor
        view.tintColor = tint
        view.isEditable = editable
        view.accessibilityHint = editable ? nil : placeholder
        context.coordinator.placeholder?.text = placeholder
        context.coordinator.placeholder?.textColor = placeholderColor
        context.coordinator.placeholder?.isHidden = !text.isEmpty
        if context.coordinator.focusToken != focusToken {
            context.coordinator.focusToken = focusToken
            DispatchQueue.main.async { view.becomeFirstResponder() }
        }
        context.coordinator.recalculate(view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: GrowingTextView
        weak var placeholder: UILabel?
        var focusToken: Int

        init(_ parent: GrowingTextView) {
            self.parent = parent
            self.focusToken = parent.focusToken
        }

        func textViewDidChange(_ textView: UITextView) {
            if textView.text.count > parent.limit { textView.text = String(textView.text.prefix(parent.limit)) }
            parent.text = textView.text
            placeholder?.isHidden = !textView.text.isEmpty
            recalculate(textView)
        }

        func recalculate(_ view: UITextView) {
            let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width - 120
            let fitting = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            let line = view.font?.lineHeight ?? 20
            let maxHeight = line * 5 + 18
            let target = min(max(36, fitting), maxHeight)
            view.isScrollEnabled = fitting > maxHeight
            if abs(parent.height - target) > 0.5 {
                DispatchQueue.main.async { self.parent.height = target }
            }
        }
    }
}
