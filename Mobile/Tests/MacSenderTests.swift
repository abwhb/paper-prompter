import CryptoKit
import Foundation
import Network

// Replace the signed iOS Keychain and LAN discovery only. The outbox, sockets,
// authentication, SwiftUI-facing state, Mac receiver and on-disk inbox are real.
private final class TestKeys: MacKeys, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [UUID: Data] = [:]
    func add(_ data: Data, slot: UUID) throws { lock.withLock { items[slot] = data } }
    func load(_ slot: UUID) throws -> Data {
        guard let data = lock.withLock({ items[slot] }) else { throw MacWire.unavailable }
        return data
    }
    func remove(_ slot: UUID) throws { lock.withLock { items[slot] = nil } }
    var count: Int { lock.withLock { items.count } }
}

@main struct MacSenderTests {
    static func rejects(_ operation: () throws -> Void, line: UInt = #line) {
        do { try operation(); fatalError("Expected rejection at line \(line)") } catch {}
    }

    static func authenticatedReply(_ object: [String: Any], key: SymmetricKey) throws -> Data {
        let plain = try JSONSerialization.data(withJSONObject: object)
        return try AES.GCM.seal(plain, using: key, authenticating: PhoneWire.ack).combined!
    }

    static func checkProtocol(_ pair: PhonePair) throws {
        let code = pair.code("192.168.18.2")
        let (mac, data) = try MacWire.Destination.scan(code)
        precondition(mac.serviceID == pair.identifier && data == pair.key)
        for good in ["10.0.1.2", "172.16.0.2", "172.31.254.254", "169.254.25.88"] {
            _ = try MacWire.Destination.scan(pair.code(good))
        }
        for bad in ["127.0.0.1", "172.32.1.2", "192.168.3.256", "192.168.1.02", "10.1.1.1%en0", "10.1.1.1:80",
                    "0.0.0.0", "203.0.113.12", "::1", "example.org", "10.0", "10.0.0.1|"] {
            rejects { _ = try MacWire.Destination.scan(pair.code(bad)) }
        }
        for bad in [String(code.dropLast()), code + "0", code + "|", code.replacingOccurrences(of: "SP1", with: "SP2"),
                    code.replacingOccurrences(of: pair.identifier, with: "x")] {
            rejects { _ = try MacWire.Destination.scan(bad) }
        }
        let id = UUID()
        let key = SymmetricKey(data: data)
        for bad in [Idea(title: "Just a title"), Idea(notes: "  \n"), Idea(source: "https://user:pass@example.org"),
                    Idea(source: "file:///private"), Idea(source: "https://example.org/a b"),
                    Idea(notes: "bad\0"), Idea(title: String(repeating: "x", count: 2049), notes: "ok"),
                    Idea(script: String(repeating: "🎬", count: 131073)),
                    Idea(notes: String(repeating: "\n", count: 524287) + "x")] {
            rejects { _ = try MacWire.seal(bad, id: id, key: key) }
        }
        let secret = "test-recording.m4a"
        let idea = Idea(notes: "A note", shots: [Shot(text: "Private shot")], voice: [secret], takes: ["private.mp4"])
        let frame = try MacWire.seal(idea, id: id, key: key)
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: frame), using: key, authenticating: PhoneWire.send)
        let object = try JSONSerialization.jsonObject(with: plain) as! [String: Any]
        precondition(Set(object.keys) == ["id", "version", "title", "source", "notes", "script"])
        let receipt = Data(try PhoneWire.receipt(for: id, pair: pair).dropFirst(4))
        try MacWire.verify(receipt, id: id, key: key)
        rejects { try MacWire.verify(receipt, id: UUID(), key: key) }
        rejects { try MacWire.verify(receipt, id: id, key: SymmetricKey(size: .bits256)) }
        rejects { try MacWire.verify(frame, id: id, key: key) }
        rejects { try MacWire.verify(Data(repeating: 1, count: 4097), id: id, key: key) }
        var tampered = receipt
        tampered[0] ^= 1
        rejects { try MacWire.verify(tampered, id: id, key: key) }
        for invalid in [["id": id.uuidString, "version": 1, "status": "pending"],
                        ["id": id.uuidString, "version": 2, "status": "saved"],
                        ["id": id.uuidString, "version": true, "status": "saved"]] as [[String: Any]] {
            let reply = try authenticatedReply(invalid, key: key)
            rejects { try MacWire.verify(reply, id: id, key: key) }
        }
        print("PASS pairing, LAN validation, payload limits, text-only fields and authenticated saved receipts")
    }

    // A Mac can go to sleep or the scanned address can be reassigned.
    // A stalled peer, huge length or truncated reply must not hang the UI.
    static func checkDeadlines() async throws {
        let queue = DispatchQueue(label: "Someplace.Tests.Receipt")
        for malformed in [Data(), Data([0xff, 0xff, 0xff, 0xff]), Data([0, 0, 0, 28, 3])] {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let listener = try NWListener(using: parameters)
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { state in
                if case .ready = state { ready.signal() }
            }
            listener.newConnectionHandler = { peer in
                peer.start(queue: queue)
                queue.asyncAfter(deadline: .now() + 2) { peer.cancel() }
                guard !malformed.isEmpty else { return }
                peer.receive(minimumIncompleteLength: 32, maximumLength: 32) { _, _, _, _ in
                    peer.send(content: malformed, completion: .contentProcessed { _ in peer.cancel() })
                }
            }
            listener.start(queue: queue)
            defer { listener.cancel() }
            precondition(ready.wait(timeout: .now() + 4) == .success)
            let client = NWConnection(host: "127.0.0.1", port: listener.port!, using: .tcp)
            let request = MacSocket(connection: client, deadline: 0.35)
            let start = ContinuousClock.now
            do {
                _ = try await request.request(Data(repeating: 0, count: 28))
                fatalError("Malformed receipt was accepted")
            } catch {}
            precondition(start.duration(to: .now) < .seconds(1.8))
        }
        print("PASS bounded wait for silent peer, oversized receipt and truncated reply")
    }

    @MainActor static func wait(_ model: MacSender) async throws {
        for _ in 0..<800 {
            if !model.busy { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        fatalError("Delivery timeout")
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Someplace-test-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let server = PhoneServer(root: root.appendingPathComponent("Inbox"))
        let pair = try server.store.enable()
        try checkProtocol(pair)
        try await checkDeadlines()
        let ready = DispatchSemaphore(value: 0)
        var port: UInt16 = 0
        var inserts = 0
        server.onInsert = { _ in inserts += 1 }
        try server.queue.sync {
            try server.start(pair) { port = $0; ready.signal() }
        }
        defer { server.queue.sync { server.stop() } }
        precondition(ready.wait(timeout: .now() + 6) == .success)
        let realPort = NWEndpoint.Port(rawValue: port)!
        let exchange: MacOutbox.Exchange = { _, frame in
            let connection = NWConnection(host: "127.0.0.1", port: realPort, using: .tcp)
            return (try await MacSocket(connection: connection).request(frame), "192.168.14.51")
        }
        let keys = TestKeys()
        let box = MacOutbox(root: root.appendingPathComponent("Outbox"), keys: keys)
        let first = MacSender(outbox: box) { destination, frame in
            _ = try await exchange(destination, frame) // Simulate a lost reply after the receiver saved it.
            throw MacWire.unavailable
        }
        first.pair(pair.code("192.168.1.4"))
        try await wait(first)
        precondition(first.paired && keys.count == 1)
        let note = Idea(title: "The question", source: "https://example.org/watch?v=123#t=20", notes: "First line\nاردو 🎬", script: "# HOOK: Show the opening")
        first.send(note)
        first.retry()
        try await wait(first)
        precondition(first.pending == 1 && first.status.contains("queued"))
        let entry = try box.entries()[0]
        let frame = try Data(contentsOf: entry)
        let saved = try server.queue.sync { try server.store.load() }
        precondition(saved.count == 1 && saved[0].brief == [note.title, note.source, note.notes, note.script].joined(separator: "\n\n"))
        precondition(!frame.contains(Data(note.title.utf8)) && !frame.contains(pair.key))
        let metadata = try Data(contentsOf: box.root.appendingPathComponent("destination.json"))
        precondition(!metadata.contains(Data(pair.key.base64EncodedString().utf8)))
        print("PASS real loopback delivery, Mac inbox text, and encrypted pending copy after dropped receipt")

        let wrong = MacSender(outbox: box) { _, _ in
            (Data(try PhoneWire.receipt(for: UUID(), pair: pair).dropFirst(4)), "192.168.14.55")
        }
        wrong.retry()
        try await wait(wrong)
        precondition(wrong.pending == 1)
        let unchanged = try box.destination()
        precondition(unchanged.host == "192.168.1.4")
        let same = try Data(contentsOf: entry)
        precondition(frame == same)
        rejects { try box.pair(PhonePair().code("192.168.1.9")) }
        try box.pair(pair.code("192.168.2.20"))
        let refreshed = try box.destination()
        precondition(refreshed.host == "192.168.2.20" && keys.count == 1)

        let next = MacSender(outbox: box, exchange: exchange)
        precondition(next.paired && next.pending == 1)
        next.retry()
        try await wait(next)
        precondition(next.pending == 0 && next.status == "Saved in your Mac inbox.")
        precondition(server.queue.sync { inserts } == 1)
        let cached = try box.destination()
        precondition(cached.host == "192.168.14.51")
        print("PASS restart, wrong receipt retention, same-Mac re-pair and deduplicated retry")
        for idea in [Idea(source: "https://example.org/"), Idea(notes: "A note only"), Idea(script: "# BLOCK: Script only")] {
            next.send(idea)
            try await wait(next)
            precondition(next.pending == 0 && next.status == "Saved in your Mac inbox.")
        }
        let all = try server.queue.sync { try server.store.load() }
        precondition(all.count == 4 && all.contains(where: { $0.brief == "A note only" }))
        for _ in 0..<100 { try box.enqueue(Idea(notes: "Queued note")) }
        rejects { try box.enqueue(Idea(notes: "Overflow")) }
        let final = MacSender(outbox: box, exchange: exchange)
        precondition(final.pending == 100)
        final.forget()
        try await wait(final)
        precondition(!final.paired && final.pending == 0 && keys.count == 0 && !fm.fileExists(atPath: box.root.path))
        print("PASS standalone link, note and script, queue cap, and forget removing queued copies and key")
    }
}
