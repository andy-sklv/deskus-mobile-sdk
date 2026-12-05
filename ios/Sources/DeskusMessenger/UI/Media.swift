import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Картинка на весь экран: масштаб жестами, «Поделиться», «Закрыть».
final class ImageViewerController: UIViewController, UIScrollViewDelegate {
    private let url: URL
    private let imageTitle: String
    private let scroll = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)

    init(url: URL, title: String) {
        self.url = url
        self.imageTitle = title
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не поддерживается") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = scroll.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = imageTitle
        imageView.accessibilityTraits = .image
        scroll.addSubview(imageView)

        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        let close = makeButton("xmark", "Закрыть", #selector(closeTapped))
        let share = makeButton("square.and.arrow.up", "Поделиться", #selector(shareTapped))
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            share.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            share.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
        ])

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(closeTapped))
        swipe.direction = .down
        scroll.addGestureRecognizer(swipe)

        spinner.startAnimating()
        Task { @MainActor in
            let image = await ImageCache.shared.load(url)
            spinner.stopAnimating()
            imageView.image = image
            if image == nil { imageView.accessibilityLabel = "Картинка не загрузилась" }
        }
    }

    private func makeButton(_ symbol: String, _ label: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: action, for: .touchUpInside)
        view.addSubview(button)
        button.widthAnchor.constraint(equalToConstant: 44).isActive = true
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        if scroll.zoomScale > 1 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            scroll.zoom(to: CGRect(x: point.x - 60, y: point.y - 60, width: 120, height: 120), animated: true)
        }
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func shareTapped() {
        let item: Any = imageView.image ?? url
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }
}

/// Выбор фото (PHPicker — без доступа ко всей галерее) и файлов (UIDocumentPicker).
@MainActor
final class AttachmentPicker: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    private var completion: ((PickedFile?) -> Void)?
    private var keepAlive: AttachmentPicker?

    func pickPhoto(from host: UIViewController, _ done: @escaping (PickedFile?) -> Void) {
        completion = done
        keepAlive = self
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func pickFile(from host: UIViewController, _ done: @escaping (PickedFile?) -> Void) {
        completion = done
        keepAlive = self
        let types: [UTType] = [.image, .pdf, .plainText, .commaSeparatedText, .rtf, .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        host.present(picker, animated: true)
    }

    private func finish(_ file: PickedFile?) {
        let done = completion
        completion = nil
        keepAlive = nil
        done?(file)
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor in
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider else { return finish(nil) }
            let file = await Self.loadImage(provider)
            finish(file)
        }
    }

    /// Фото — в JPEG (HEIC сервер не примет), длинная сторона до 2048 точек.
    private static func loadImage(_ provider: NSItemProvider) async -> PickedFile? {
        let isGif = provider.hasItemConformingToTypeIdentifier(UTType.gif.identifier)
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, let image = UIImage(data: data) else { return continuation.resume(returning: nil) }
                if isGif {
                    return continuation.resume(returning: PickedFile(data: data, name: "gif-\(Self.stamp()).gif", mimeType: "image/gif"))
                }
                let scaled = Self.downscale(image, maxSide: 2048)
                guard let jpeg = scaled.jpegData(compressionQuality: 0.85) else { return continuation.resume(returning: nil) }
                let base = (suggested?.nonEmpty ?? "Фото-\(Self.stamp())").replacingOccurrences(of: "/", with: "-")
                continuation.resume(returning: PickedFile(data: jpeg, name: "\(base).jpg", mimeType: "image/jpeg"))
            }
        }
    }

    nonisolated private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    nonisolated private static func downscale(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return image }
        let scale = maxSide / longest
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Task { @MainActor in
            guard let url = urls.first else { return finish(nil) }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return finish(nil) }
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            finish(PickedFile(data: data, name: url.lastPathComponent, mimeType: mime))
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in finish(nil) }
    }
}
