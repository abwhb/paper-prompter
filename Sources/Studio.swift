import SwiftUI
import UniformTypeIdentifiers

struct Library {
    var directory: URL
    var draft: URL { directory.appendingPathComponent("Current.txt") }
    var history: URL { directory.appendingPathComponent("Drafts") }
    func save(_ text: String) throws {
        guard text.utf8.count <= 512 * 1024 else {
            throw CaptureIssue(message: "Trim the script to 512 KB or export it as a text file.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(text.utf8).write(to: draft, options: .atomic)
    }
    func archive(_ text: String) throws {
        guard !text.isEmpty else { return }
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let title = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Draft"
        let slug = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        let date = Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
        let name = "\(date) \(slug.prefix(28)) \(UUID().uuidString.prefix(4)).txt"
        try Data(text.utf8).write(to: history.appendingPathComponent(name), options: .withoutOverwriting)
    }
    static func read(_ url: URL) throws -> String {
        guard url.isFileURL, (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true,
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 512 * 1024 else {
            throw CaptureIssue(message: "Choose a UTF-8 text file up to 512 KB.")
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        guard !text.contains("\0") else { throw CaptureIssue(message: "Choose a plain text script.") }
        return text
    }
}

final class Studio: ObservableObject {
    let capture: Capture
    let control = Transport()
    let inbox: PhoneInbox
    let library: Library
    let defaults: UserDefaults
    @Published var panel = "Script"
    @Published var focus = false
    @Published var message = ""
    @Published var saved = true
    @Published var options: ReaderOptions {
        didSet {
            defaults.set(try? JSONEncoder().encode(options), forKey: "reader")
            if options.directions != oldValue.directions {
                paragraphs = script.selected(choices, directions: options.directions)
            }
        }
    }
    @Published var choices = Choices() { didSet { rebuild() } }
    @Published var script: Script
    @Published var paragraphs = [Script.Paragraph]()
    @Published var source: String {
        didSet {
            script = Script(source)
            if choices.hook >= script.hooks.count && choices.hook > 0 { choices.hook = 0 }
            if choices.ending >= script.endings.count && choices.ending > 0 { choices.ending = 0 }
            rebuild()
            saved = false
            delayed?.invalidate()
            delayed = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in self?.save() }
        }
    }
    weak var window: NSWindow?
    private var delayed: Timer?
    private var monitor: Any?
    var folder: URL {
        options.folder.isEmpty ? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Paper Prompter") : URL(fileURLWithPath: options.folder)
    }
    var takes: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return all.filter { ["mov","m4a","mp4","webm"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    init(library: Library, defaults: UserDefaults = .standard, capture: Capture? = nil) throws {
        self.capture = capture ?? Capture(defaults: defaults)
        self.library = library
        self.inbox = PhoneInbox(directory: library.directory)
        self.defaults = defaults
        let data = defaults.data(forKey: "reader") ?? Data()
        options = (try? JSONDecoder().decode(ReaderOptions.self, from: data)) ?? ReaderOptions()
        let initial = FileManager.default.fileExists(atPath: library.draft.path) ? try Library.read(library.draft) : sample
        source = initial
        script = Script(initial)
        paragraphs = script.selected(choices, directions: options.directions)
        self.capture.onStart = { [weak self] in
            guard let self, self.options.autoScroll else { return }
            self.control.reset()
            self.control.start(countdown: self.options.countdown)
        }
        self.capture.onFinish = { [weak self] in self?.control.pause() }
    }

    // A queued picker event may arrive after recording starts. Reject it before
    // touching published preferences or tearing down a file that's still open.
    func input<Value: Equatable>(_ key: WritableKeyPath<ReaderOptions, Value>) -> Binding<Value> {
        Binding(get: { self.options[keyPath: key] }, set: { value in
            guard self.capture.canEditInputs, self.options[keyPath: key] != value else { return }
            let audioOnly = self.options.audioOnly
            self.options[keyPath: key] = value
            let switching = self.capture.phase == .ready && self.options.audioOnly == audioOnly
            self.capture.issue = ""
            self.capture.disconnect(then: switching ? self.options : nil)
        })
    }

    func rebuild() {
        control.reset()
        paragraphs = script.selected(choices, directions: options.directions)
    }
    func save() {
        delayed?.invalidate()
        guard !saved else { return }
        do { try library.save(source); saved = true; message = "" }
        catch { message = "Draft not saved. \(error.localizedDescription)" }
    }
    func replace(_ text: String) {
        guard !capture.locked else { message = "Finish recording, then open the script again."; return }
        guard text.utf8.count <= 512 * 1024 else { message = "The script is over 512 KB."; return }
        do {
            if source != text { try library.archive(source) }
            window?.makeFirstResponder(nil)
            choices = Choices()
            source = text
            panel = "Script"
            focus = false
            save()
        } catch { message = "Couldn’t back up your draft. \(error.localizedDescription)" }
    }
    func load(_ url: URL) {
        do { replace(try Library.read(url)) }
        catch { message = error.localizedDescription }
    }
    func open(history: Bool = false) {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.plainText, .text, UTType(filenameExtension: "md") ?? .text]
        picker.message = "Open a copy. Your current script will be kept in Drafts."
        if history { picker.directoryURL = library.history }
        if picker.runModal() == .OK, let url = picker.url { load(url) }
    }
    func export() {
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.plainText]
        picker.nameFieldStringValue = "Script.txt"
        if picker.runModal() == .OK, let url = picker.url {
            do { try Data(source.utf8).write(to: url, options: .atomic) }
            catch { message = error.localizedDescription }
        }
    }
    func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = "Save takes here"
        if picker.runModal() == .OK, let url = picker.url { options.folder = url.path }
    }
    func openFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch { message = error.localizedDescription }
    }
    func record() {
        window?.makeFirstResponder(nil)
        if capture.locked { capture.stop(); control.pause(); return }
        guard capture.phase == .ready else { panel = "Inputs"; focus = false; return }
        let hook = choices.everyHook ? "All hooks" : (script.hooks.indices.contains(choices.hook) ? script.hooks[choices.hook].title : "Script")
        capture.record(folder: folder, hook: hook)
    }
    func setFocus(_ value: Bool) {
        window?.makeFirstResponder(nil)
        focus = value
    }
    func keyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                  window.attachedSheet == nil, NSApp.modalWindow == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            if window.firstResponder is NSTextView {
                if event.keyCode == 53 { window.makeFirstResponder(nil); return nil }
                return event
            }
            switch event.keyCode {
            case 53: self.setFocus(false)
            case 49: if !event.isARepeat { self.control.toggle() }
            case 123: self.control.nudge(-1)
            case 124: self.control.nudge(1)
            case 125: self.options.speed = max(40, self.options.speed - 5)
            case 126: self.options.speed = min(280, self.options.speed + 5)
            default:
                guard !event.isARepeat else { return event }
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "r": self.control.reset()
                case "c": self.record()
                case "f": self.setFocus(!self.focus)
                default: return event
                }
            }
            return nil
        }
    }
}
