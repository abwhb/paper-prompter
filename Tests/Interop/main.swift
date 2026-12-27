import SwiftUI
import Foundation

// Standalone, disposable receiver for the Java sender. The QR contains only a test key.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let receiver = PhoneServer(root: directory.appendingPathComponent("Inbox"))
let pair = try receiver.store.enable()
let image = PhoneInbox.qr(pair.code("192.168.18.2"))!
let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
try png.write(to: directory.appendingPathComponent("code.png"))
var insertions = 0
receiver.onInsert = { _ in insertions += 1 }
let ready = DispatchSemaphore(value: 0)
try receiver.queue.sync {
    try receiver.start(pair) { port in
        print(port)
        fflush(stdout)
        ready.signal()
    }
}
guard ready.wait(timeout: .now() + 8) == .success else { exit(2) }
guard readLine() == "finish" else { exit(3) }
try receiver.queue.sync {
    receiver.stop()
    let notes = try receiver.store.load()
    guard insertions == 3, notes.count == 3,
          let combined = notes.first(where: { $0.title == "Voice idea" }),
          combined.brief == "Voice idea\n\nhttps://example.org/watch?a=2&b=3#clip\n\nLine one\nاردو 🎬\n\n# HOOK: Test",
          notes.contains(where: { $0.brief == "https://example.org/research" }),
          notes.contains(where: { $0.brief == "a note by itself" }) else { exit(4) }
    let scratch = NSPasteboard.withUniqueName()
    defer { scratch.releaseGlobally() }
    guard PhoneInbox.copy(combined.brief, to: scratch),
          scratch.string(forType: .string) == combined.brief else { exit(5) }
    print("3 unique saved items. ChatGPT text verified on an isolated macOS pasteboard.")
}
