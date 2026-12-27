import SwiftUI
import AVFoundation

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
var checks = 0
func check(_ value: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !value { print("Line \(line): \(message)"); exit(1) }
}
func pump(_ time: Double = 0.08) { RunLoop.main.run(until: Date().addingTimeInterval(time)) }
func run() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suite) }
    let library = Library(directory: root)
    let studio = try Studio(library: library, defaults: defaults)
    try testInbox(studio, root)
    check(studio.script.hooks.count == 2, "hook count")
    check(studio.script.endings.count == 2, "ending count")
    let fixture = "# HOOK: A\r\n[smile] One / **two words**\n# hook B\nThree\n# BLOCK: Repeat\n[show: invisible]\nFour\n(optional) Five\n# BLOCK: Repeat\nSix\n# ENDING: Out\nSeven"
    studio.replace(fixture)
    func all() -> [Script.Token] { studio.paragraphs.flatMap(\.tokens) }
    func spoken() -> String { all().filter(\.spoken).map(\.text).joined(separator: " ") }
    check(spoken() == "One two words Four Five Six Seven", "spoken text")
    check(all().filter { $0.style == .accent }.count == 2, "accent")
    check(all().filter { $0.style == .beat }.count == 1, "beat")
    check(all().filter { $0.style == .direction }.count == 1, "show excluded")
    studio.options.directions = false
    check(!all().contains { $0.style == .direction }, "hide directions")
    studio.choices.optional = false
    studio.choices.omitted = [2]
    check(spoken() == "One two words Six Seven", "duplicate block names")
    studio.choices.hook = 1
    check(spoken() == "Three Six Seven", "alternate hook")
    studio.choices.everyHook = true
    studio.choices.hooksOnly = true
    check(spoken() == "One two words Three", "hooks only")
    studio.replace("Plain text with https://example.org and 1/2")
    check(spoken() == studio.source, "plain text")
    check(try Library.read(library.draft) == studio.source, "saved draft")
    let archived = try FileManager.default.contentsOfDirectory(at: library.history, includingPropertiesForKeys: nil)
    check(try archived.contains { try Library.read($0) == fixture }, "import archives prior draft")
    studio.options.speed = 185
    let reopened = try Studio(library: library, defaults: defaults)
    check(reopened.options.speed == 185 && reopened.source == studio.source, "preferences and draft persisted")
    studio.replace(sample)
    let narrow = Layout(studio.paragraphs, width: 240, options: studio.options)
    let wide = Layout(studio.paragraphs, width: 900, options: studio.options)
    check(narrow.rows.count > wide.rows.count, "wrap")
    check(abs(narrow.total - wide.total) < 0.0001, "pace independent of wrapping")
    check(narrow.words == wide.words, "word count")
    check(narrow.index(at: narrow.total) == narrow.rows.count-1, "last line")
    check(Update.version("v1.10.0")!.lexicographicallyPrecedes(Update.version("v2.0.0")!), "numeric versions")
    check(Update.version("v1.0-beta") == nil, "invalid tag")
    let url = try Capture.newURL(folder: root, hook: "../../a/b", audioOnly: true)
    check(url.pathExtension == "m4a" && url.deletingLastPathComponent().standardizedFileURL.path == root.path, "safe filenames")
    check(try Capture.newURL(folder: root, hook: "v", audioOnly: false).pathExtension == "mov", "video extension")
    check(studio.capture.phase == .idle && studio.capture.session == nil, "no automatic capture")
    print("Enumerated \(studio.capture.cameras.count) cameras and \(studio.capture.microphones.count) microphones without starting capture.")
    let control = studio.control
    let stage = PaperStage(frame: NSRect(x: 0, y: 0, width: 590, height: 500))
    stage.transport = control
    control.stage = stage
    stage.paragraphs = studio.paragraphs
    stage.reflow()
    pump()
    control.nudge(1)
    check(control.position == stage.script.rows[1].start, "nudge")
    control.reset()
    control.start(countdown: true)
    check(control.count == 3, "count in")
    control.pause()
    check(!control.running && control.count == 0, "cancel")
    control.start(countdown: false)
    pump()
    control.pause()
    check(control.position > 0, "play")
    let before = control.position
    pump()
    check(control.position == before, "pause")
    control.move(to: 1e9)
    check(control.progress == 1 && control.remaining == 0, "end")
    control.reset()
    studio.options = ReaderOptions()
    let view = NSHostingView(rootView: Workspace(studio: studio, control: control, capture: studio.capture))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1170, height: 726), styleMask: [.titled], backing: .buffered, defer: false)
    window.alphaValue = 0
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    window.orderFront(nil)
    for panel in ["Script", "Take", "Reading", "Inputs"] {
        studio.panel = panel
        pump(0.2)
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        check(control.stage?.bounds.width ?? 0 > 350, "visible reader in \(panel)")
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/.work/\(panel).png"))
        if panel == "Reading" { window.setContentSize(NSSize(width: 940, height: 615)) }
    }
    testCameraOptions(defaults: defaults, capture: studio.capture)
    if let phone = studio.capture.cameras.first(where: { $0.continuity }) {
        studio.options.camera = phone.id
        if let mode = phone.modes.first(where: { $0.size == FrameSize(1920, 1080) && $0.fps == 60 }) {
            studio.capture.setMode(mode, for: phone)
        }
        studio.capture.setZoom(2, for: phone)
        window.setContentSize(NSSize(width: 1190, height: 755))
        pump(0.2)
        view.layoutSubtreeIfNeeded()
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/.work/iPhone.png"))
    }
    window.orderOut(nil)
    testShutdown(studio: studio)
    try testRecordingTransitions(studio: studio, folder: root)
    try testReconnect(studio: studio, folder: root)
    try testSwitching(library: library, defaults: defaults)
}
do { try run() } catch { print(error); exit(1) }
Task { @MainActor in
    do { try await testZoomMovie(); print("\(checks) checks passed"); exit(0) }
    catch { print(error); exit(1) }
}
RunLoop.main.run()
