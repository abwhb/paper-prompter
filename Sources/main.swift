import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var studio: Studio?
    var window: NSWindow?
    private var pending = [URL]()

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
            let library = Library(directory: support.appendingPathComponent("Paper Prompter"))
            let studio = try Studio(library: library)
            self.studio = studio
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1190, height: 755),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            self.window = window
            window.title = "Paper Prompter"
            window.tabbingMode = .disallowed
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.backgroundColor = NSColor(srgbRed: 0.985, green: 0.973, blue: 0.925, alpha: 1)
            window.appearance = NSAppearance(named: .aqua)
            window.titlebarAppearsTransparent = true
            window.contentMinSize = NSSize(width: 940, height: 615)
            let view = NSHostingView(rootView: Workspace(studio: studio, control: studio.control, capture: studio.capture))
            view.sizingOptions = []
            window.contentView = view
            window.center()
            window.setFrameAutosaveName("Main")
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(nil)
            studio.window = window
            studio.inbox.showWindow = { [weak window] in
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
            }
            studio.inbox.restore()
            studio.keyMonitor()
            menus()
            NSApp.activate(ignoringOtherApps: true)
            for url in pending { studio.load(url) }
            pending.removeAll()
        } catch {
            let warning = NSAlert(error: error)
            warning.messageText = "Couldn’t open Paper Prompter. Your draft is unchanged."
            warning.runModal()
            NSApp.terminate(nil)
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let studio { studio.load(url) } else { pending.append(url) }
        }
        window?.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Never hide a live camera, microphone, recording, or an unsaved draft.
        if let studio, studio.inbox.pair != nil, studio.capture.phase == .idle,
           studio.capture.session == nil, !studio.capture.locked {
            studio.save()
            if studio.saved {
                studio.control.pause()
                sender.orderOut(nil)
                return false
            }
        }
        NSApp.terminate(nil)
        return false
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio else { return .terminateNow }
        if studio.capture.locked {
            studio.message = "Stop the recording and wait for it to save before quitting."
            NSSound.beep()
            return .terminateCancel
        }
        studio.save()
        if !studio.saved {
            let warning = NSAlert()
            warning.messageText = "Your script hasn’t saved"
            warning.informativeText = "Export a copy before quitting to keep your changes."
            warning.addButton(withTitle: "Keep editing")
            warning.addButton(withTitle: "Quit without saving")
            if warning.runModal() != .alertSecondButtonReturn { return .terminateCancel }
        }
        if studio.capture.session != nil {
            studio.capture.onDisconnect = { sender.reply(toApplicationShouldTerminate: true) }
            studio.capture.disconnect()
            return .terminateLater
        }
        return .terminateNow
    }
    @objc func showInbox() { studio?.inbox.show() }
    @objc func updates() { if studio?.capture.locked == false { Update.check() } }
    @objc func openScript() { studio?.open() }
    @objc func newScript() { studio?.replace("") }
    @objc func exportScript() { studio?.export() }
    @objc func drafts() { studio?.open(history: true) }
    @objc func takes() { studio?.openFolder() }
    func menus() {
        let bar = NSMenu()
        func add(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
            return menu
        }
        let app = add("Paper Prompter")
        app.addItem(withTitle: "About Paper Prompter", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Check for Updates…", action: #selector(updates), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Paper Prompter", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Paper Prompter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = add("File")
        file.addItem(withTitle: "New Script", action: #selector(newScript), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Open a Copy…", action: #selector(openScript), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Phone Inbox…", action: #selector(showInbox), keyEquivalent: "i").target = self
        file.addItem(withTitle: "Previous Drafts…", action: #selector(drafts), keyEquivalent: "O").target = self
        file.addItem(withTitle: "Export Script…", action: #selector(exportScript), keyEquivalent: "s").target = self
        file.addItem(withTitle: "Takes Folder", action: #selector(takes), keyEquivalent: "t").target = self
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = add("Edit")
        for (label, action, key) in [("Undo","undo:","z"), ("Redo","redo:","Z"), ("Cut","cut:","x"),
                                      ("Copy","copy:","c"), ("Paste","paste:","v"), ("Select All","selectAll:","a")] {
            edit.addItem(withTitle: label, action: Selector(action), keyEquivalent: key)
        }
        let window = add("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.command,.control]
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }
}

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
