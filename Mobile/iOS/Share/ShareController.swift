import PhotosUI
import UIKit
import UniformTypeIdentifiers

final class ShareController: UIViewController, PHPickerViewControllerDelegate {
    private let headline = UILabel(), hint = UILabel(), angle = UITextField(), save = UIButton(type: .system)
    private let choose = UIButton(type: .system), preview = UIImageView(),
        spinner = UIActivityIndicatorView(style: .medium)
    private var item = Idea()
    private var disk: Notebook?
    private var staged: Notebook?
    private var committed = false
    private var cancelled = false
    private var work: Task<Void, Never>?
    private let ink = UIColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1)
    private let red = UIColor(red: 0.72, green: 0.16, blue: 0.09, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        view.backgroundColor = UIColor(red: 1, green: 0.96, blue: 0.88, alpha: 1)
        let close = UIButton(type: .system)
        close.setTitle("Cancel", for: .normal)
        close.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        close.tintColor = red
        let brand = UILabel()
        brand.text = "Someplace"
        brand.font = .systemFont(ofSize: 20, weight: .black)
        let mark = UIImageView(image: UIImage(named: "mark"))
        mark.layer.cornerRadius = 8
        mark.clipsToBounds = true
        mark.widthAnchor.constraint(equalToConstant: 34).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let bar = UIStackView(arrangedSubviews: [mark, brand, spinner, close])
        bar.alignment = .center
        bar.spacing = 10
        bar.axis = .horizontal
        headline.text = "Save to notebook"
        headline.font = .preferredFont(forTextStyle: .title2)
        headline.accessibilityTraits.insert(.header)
        headline.numberOfLines = 0
        headline.adjustsFontForContentSizeCategory = true
        hint.font = .preferredFont(forTextStyle: .body)
        hint.adjustsFontForContentSizeCategory = true
        angle.font = .preferredFont(forTextStyle: .body)
        angle.adjustsFontForContentSizeCategory = true
        angle.accessibilityLabel = "What caught your eye? (optional)"
        close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        choose.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        mark.isAccessibilityElement = false
        hint.text = "Reading the share…"
        hint.numberOfLines = 0
        hint.textColor = .darkGray
        preview.clipsToBounds = true
        preview.layer.cornerRadius = 13
        preview.backgroundColor = ink
        preview.contentMode = .scaleAspectFit
        preview.isHidden = true
        let height = preview.heightAnchor.constraint(equalToConstant: 165)
        height.priority = .defaultHigh
        height.isActive = true
        angle.placeholder = "What caught your eye? (optional)"
        angle.borderStyle = .roundedRect
        angle.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        angle.returnKeyType = .done
        angle.addTarget(self, action: #selector(endTyping), for: .editingDidEndOnExit)
        save.configuration = .filled()
        save.setTitle("Save idea", for: .normal)
        save.tintColor = ink
        save.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        save.isEnabled = false
        save.addTarget(self, action: #selector(commit), for: .touchUpInside)
        choose.configuration = .tinted()
        choose.setTitle("Add video from Photos", for: .normal)
        choose.tintColor = red
        choose.isHidden = true
        choose.addTarget(self, action: #selector(pick), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [bar, headline, preview, hint, angle, save, choose])
        stack.spacing = 14
        stack.axis = .vertical
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -22),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -18),
        ])
        preferredContentSize = CGSize(width: view.bounds.width, height: 510)
        do {
            disk = try Notebook.local()
            receive()
        } catch { hint.text = error.localizedDescription }
    }

    @objc private func endTyping() { angle.resignFirstResponder() }
    private func receive() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        let fallback = items.compactMap { $0.attributedContentText?.string }.joined(separator: " ")
        let movie = providers.first { $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }
            ?? providers.first { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }

        // iOS can offer a movie, caption and URL as representations of ONE attachment.
        // Read the actual file independently of its optional web reference. Never use
        // an image, HTML preview or URL string as movie bytes.
        let sources = providers.flatMap { provider -> [(NSItemProvider, UTType)] in
            var types: [UTType] = []
            // public.file-url itself conforms to public.url. Ask for a separate
            // web URL only when the provider can actually offer one.
            if provider.registeredTypeIdentifiers.contains(UTType.url.identifier)
                || (provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                    && !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)) {
                types.append(.url)
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                types.append(.plainText)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
                types.append(.text)
            }
            return types.map { (provider, $0) }
        }
        guard !sources.isEmpty else { return handle([fallback], movie: movie) }

        // A stalled caption must not block the movie. Ignore late callbacks once
        // the share has been handled.
        var received = [String](repeating: "", count: sources.count)
        var remaining = sources.count
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, remaining >= 0, !self.cancelled else { return }
            remaining = -1
            self.handle(received + [fallback], movie: movie)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: finish)
        for (index, source) in sources.enumerated() {
            source.0.loadItem(forTypeIdentifier: source.1.identifier, options: nil) { value, _ in
                let text: String
                if let url = value as? URL {
                    text = url.isFileURL ? "" : url.absoluteString
                } else if let data = value as? Data, data.count < 512_000 {
                    text = String(data: data, encoding: .utf8) ?? ""
                } else {
                    text = (value as? String) ?? (value as? NSAttributedString)?.string ?? ""
                }
                DispatchQueue.main.async {
                    guard remaining > 0 else { return }
                    received[index] = text
                    remaining -= 1
                    if remaining == 0 { finish() }
                }
            }
        }
    }
    private func handle(_ representations: [String], movie: NSItemProvider?) {
        guard !cancelled else { return }
        item = Idea.sharedReference(representations)
        if let movie { importVideo(movie) } else { showLink() }
    }
    private func showLink(error: String? = nil) {
        spinner.stopAnimating()
        let hasLink = !item.source.isEmpty
        let hasContent = hasLink || !item.notes.isEmpty
        choose.isHidden = item.sharedText == true && error == nil
        save.isEnabled = hasContent
        save.setTitle(hasLink ? "Save link" : (item.sharedText == true ? "Save text" : "Save idea"), for: .normal)
        headline.text = hasContent ? "Save to Research" : "Save to notebook"
        if let error {
            hint.text = hasLink ? "The video couldn’t be saved. You can still keep the link." : error
            return
        }
        if let url = Idea.link(item.source) {
            let summary = item.notes.isEmpty ? item.source : item.notes + "\n" + item.source
            hint.text = "\(Idea.sourceName(url)) · Opens online\n\(summary)"
            angle.placeholder = "Why save this? (optional)"
        } else {
            hint.text = hasContent ? item.notes : "Choose a video to save a local copy."
        }
    }
    @objc private func pick() {
        endTyping()
        let picker = VideoImport.picker()
        picker.delegate = self
        present(picker, animated: true)
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        if let result = results.first { importVideo(result.itemProvider) }
    }
    private func importVideo(_ provider: NSItemProvider) {
        // Keep previews out of the shared notebook until the user explicitly saves.
        guard disk != nil, !cancelled else { return }
        let scratch: Notebook
        do {
            scratch = try Notebook(root: FileManager.default.temporaryDirectory)
            staged = scratch
        } catch {
            showLink(error: error.localizedDescription)
            return
        }
        headline.text = "Getting your video…"
        hint.text = "Preparing a private copy for your notebook."
        spinner.startAnimating()
        save.isEnabled = false
        choose.isHidden = true
        let id = item.id
        work = Task { @MainActor [weak self] in
            do {
                let name = try await VideoImport.receive(provider, disk: scratch, id: id)
                guard let self, !self.cancelled else {
                    try? FileManager.default.removeItem(at: scratch.folder(id))
                    return
                }
                self.item.sharedText = nil
                self.item.reference = name
                self.spinner.stopAnimating()
                self.headline.text = "Save video"
                self.hint.text =
                    self.item.source.isEmpty
                    ? "Keep a copy in Someplace for offline playback."
                    : "Keep the video and its \(self.item.researchSource ?? "source") link together."
                self.save.setTitle("Save video", for: .normal)
                self.save.isEnabled = true
                if let image = await VideoImport.thumbnail(scratch.media(self.item, name)), !self.cancelled {
                    self.preview.image = image
                    self.preview.isHidden = false
                }
            } catch { if let self, !self.cancelled { self.showLink(error: error.localizedDescription) } }
        }
    }
    @objc private func commit() {
        guard let disk, save.isEnabled, !committed, !cancelled else { return }
        do {
            item.title = (angle.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let staged, item.reference != nil {
                try FileManager.default.moveItem(at: staged.folder(item.id), to: disk.folder(item.id))
                self.staged = nil
            }
            try disk.save(item)
            committed = true
            save.isEnabled = false
            extensionContext?.completeRequest(returningItems: nil)
        } catch { hint.text = error.localizedDescription }
    }
    @objc private func cancel() {
        cancelled = true
        work?.cancel()
        if !committed, item.reference != nil { try? (staged ?? disk)?.remove(item) }
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }
}
