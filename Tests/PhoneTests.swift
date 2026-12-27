import SwiftUI
import CryptoKit

func testInbox(_ studio: Studio, _ root: URL) throws {
    let folder = root.appendingPathComponent("Phone Inbox")
    let store = PhoneStore(root: folder)
    let before = studio.source
    check(try store.pairing() == nil, "receiver off by default")
    check(!FileManager.default.fileExists(atPath: folder.path), "off doesn't create pairing material")
    for address in ["192.168.0.5", "172.16.0.3", "169.254.4.12", "10.0.0.4"] {
        check(LocalAddress.allowed(address), "LAN \(address)")
    }
    for address in ["172.32.0.5", "10.0.0.400", "example.com", "9.1.1.1", "127.0.0.1",
                    "10.00.0.1", "10.1.0.4:88", "::1", "192.168.1.5."] {
        check(!LocalAddress.allowed(address), "reject non-LAN \(address)")
    }
    let pair = try store.enable()
    let code = pair.code("192.168.1.10")
    check(try store.enable().code("192.168.1.10") == code, "pairing survives relaunch")
    check(pair.key.count == 32 && pair.service.count == 22 && !pair.service.contains("|"), "Bonjour name")
    check(PhoneInbox.qr(code) != nil, "pairing QR")
    let attrs = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("pairing.json").path)
    check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "owner-only pairing")
    let id = UUID()
    func item(_ link: String, _ text: String = "", _ script: String = "", version: Int = 1) -> PhoneNote {
        PhoneNote(version: version, id: id, title: "Two openings", source: link, notes: text, script: script)
    }
    let note = item("https://example.org/reel", "Keep the quiet ending.", "Try this / first.")
    check(try store.insert(note), "save a new idea")
    check(try !store.insert(note), "no replay duplicates")
    check(try store.load() == [note], "identical inbox after reload")
    check(note.readable == note.script, "use script when present")
    let untitled = PhoneNote(version: 1, id: UUID(), title: "", source: "", notes: "\n  Opening line\nSecond line", script: "")
    check(untitled.label == "Opening line", "VoiceOver always gets a meaningful label for a multiline note")
    let scriptOnly = PhoneNote(version: 1, id: UUID(), title: "", source: "", notes: "", script: "🎥 Start with a question")
    check(scriptOnly.label == scriptOnly.script, "a script-only idea gets a readable label")
    check(item("", "note").readable == "note", "can rehearse note")
    check(note.brief == "Two openings\n\nhttps://example.org/reel\n\nKeep the quiet ending.\n\nTry this / first.", "copy visible fields")
    let scratch = NSPasteboard.withUniqueName()
    defer { scratch.releaseGlobally() }
    check(PhoneInbox.copy(note.brief, to: scratch) && scratch.string(forType: .string) == note.brief, "copy exact brief")
    check(PhoneInbox.copy(note.source, to: scratch) && scratch.string(forType: .string) == note.source, "copy just link")
    check(!PhoneInbox.copy("", to: scratch) && scratch.string(forType: .string) == note.source, "empty copy leaves pasteboard")
    for invalid in [item("file:///tmp/file"), item("https://user:pass@example.org"), item("javascript:alert(1)"),
                    item("", "   "), item("", "\0"), item("", "a", version: 2),
                    item("", String(repeating: "é", count: 262145))] {
        check((try? invalid.validate()) == nil, "reject invalid item")
    }
    check((try? store.insert(item("", "conflicting contents"))) == nil, "same ID cannot replace a saved item")
    let sealed = try AES.GCM.seal(JSONEncoder().encode(note), using: SymmetricKey(data: pair.key),
                                  authenticating: PhoneWire.send).combined!
    check(try PhoneWire.open(sealed, pair) == note, "GCM round trip")
    var changed = sealed
    changed[13] ^= 1
    check((try? PhoneWire.open(changed, pair)) == nil, "tampering rejected")
    try store.disable()
    check(try store.pairing() == nil, "revoked on disk")
    let replacement = try store.enable()
    check(replacement.id != pair.id && replacement.key != pair.key, "new pairing on reconnect")
    check((try? PhoneWire.open(sealed, replacement)) == nil, "revoked phone cannot send")

    // Show only fixture content. No QR or user clipboard in the image.
    try store.disable()
    studio.inbox.restore()
    studio.inbox.server.queue.sync {}
    pump()
    check(studio.inbox.items == [note], "inbox stays readable after turning off")
    check(studio.source == before, "a received item doesn't replace the open script")
    let view = NSHostingView(rootView: PhoneSheet(studio: studio, inbox: studio.inbox, capture: studio.capture))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 762, height: 486),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    window.orderFront(nil)
    pump()
    view.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/.work/PhoneInbox.png"))
    window.orderOut(nil)
    studio.inbox.remove(id)
    studio.inbox.server.queue.sync {}
    pump()
    check(studio.inbox.items.isEmpty, "remove")
    check(try !store.insert(note), "late receipt retry cannot restore deleted item")
    check(try store.load().isEmpty, "removal persists")
}
