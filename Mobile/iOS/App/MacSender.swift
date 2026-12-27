import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import Security

// Both the Mac receiver and Android client speak SP1. A delivery is a snapshot,
// not the original notebook ID. Retries reuse the exact frame and delivery ID.
enum MacWire {
    static let port: NWEndpoint.Port = 48571
    static let maxFrame = 1 << 20
    static let unavailable = PaperError("Still queued. Open Paper Prompter on the same Wi-Fi, allow Local Network access, then retry.")

    struct Destination: Codable {
        var host: String
        let serviceID: String
        let slot: UUID

        static func scan(_ text: String) throws -> (Destination, Data) {
            let fields = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
            guard fields.count == 4, fields[0] == "SP1", local(fields[1]),
                  fields[2].wholeMatch(of: #/[a-f0-9]{32}/#) != nil,
                  fields[3].wholeMatch(of: #/[a-f0-9]{64}/#) != nil
            else { throw PaperError("Scan the private pairing code in Paper Prompter’s Phone inbox.") }
            var hex = fields[3][...]
            var bytes = Data()
            while !hex.isEmpty {
                guard let byte = UInt8(hex.prefix(2), radix: 16) else { throw PaperError("Invalid code.") }
                bytes.append(byte)
                hex = hex.dropFirst(2)
            }
            return (Destination(host: fields[1], serviceID: fields[2], slot: UUID()), bytes)
        }
    }

    static func local(_ host: String) -> Bool {
        guard let address = IPv4Address(host), address.interface == nil else { return false }
        let octets = Array(address.rawValue)
        guard octets.map(String.init).joined(separator: ".") == host else { return false }
        switch (octets[0], octets[1]) {
        case (10, _), (172, 16...31), (192, 168), (169, 254): return true
        default: return false
        }
    }

    // A private IP can still be routed to another network. Require an address
    // on a directly attached subnet as well as binding the socket to Wi-Fi.
    static func onLink(_ host: String) -> Bool {
        var first: UnsafeMutablePointer<ifaddrs>?
        var target = in_addr()
        guard local(host), inet_pton(AF_INET, host, &target) == 1,
              getifaddrs(&first) == 0, let first else { return false }
        defer { freeifaddrs(first) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let item = ptr.pointee
            guard String(cString: item.ifa_name).hasPrefix("en"),
                  Int32(item.ifa_flags) & IFF_UP != 0,
                  let addr = item.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let mask = item.ifa_netmask else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            let bits = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            if bits != 0 && ip & bits == target.s_addr & bits { return true }
        }
        return false
    }

    static func seal(_ idea: Idea, id: UUID, key: SymmetricKey) throws -> Data {
        let source = idea.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard [source, idea.notes, idea.script].contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw PaperError("Add a link, note or script first.") }
        guard source.isEmpty || (Idea.link(source) != nil && source.rangeOfCharacter(from: .whitespacesAndNewlines) == nil)
        else { throw PaperError("Use a complete web link without a username or password.") }
        guard idea.title.utf8.count <= 2048, source.utf8.count <= 8192,
              idea.notes.utf8.count <= 524288, idea.script.utf8.count <= 524288,
              ![idea.title, source, idea.notes, idea.script].contains(where: { $0.utf8.contains(0) })
        else { throw PaperError("Check your link and shorten the title, notes or script.") }
        let body = try JSONSerialization.data(withJSONObject: [
            "version": 1, "id": id.uuidString, "title": idea.title,
            "source": source, "notes": idea.notes, "script": idea.script
        ], options: [.withoutEscapingSlashes])
        guard body.count <= maxFrame - 28,
              let sealed = try AES.GCM.seal(body, using: key, authenticating: Data("someplace-send-v1".utf8)).combined
        else { throw PaperError("This idea is over 1 MB. Shorten it and try again.") }
        return sealed
    }

    static func verify(_ reply: Data, id: UUID, key: SymmetricKey) throws {
        struct Receipt: Decodable { let version: Int; let id: UUID; let status: String }
        guard (28...4096).contains(reply.count) else { throw unavailable }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: reply), using: key, authenticating: Data("someplace-ack-v1".utf8))
        let ack = try JSONDecoder().decode(Receipt.self, from: plain)
        guard ack.version == 1, ack.id == id, ack.status == "saved" else { throw unavailable }
    }
}

protocol MacKeys: Sendable {
    func add(_ data: Data, slot: UUID) throws
    func load(_ slot: UUID) throws -> Data
    func remove(_ slot: UUID) throws
}

private struct MacKeychain: MacKeys {
    private func query(_ slot: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Someplace.MacInbox.v1",
         kSecAttrAccount as String: slot.uuidString]
    }
    private let locked = PaperError("Couldn’t access the pairing key. Unlock this device and try again.")

    func add(_ data: Data, slot: UUID) throws {
        var item = query(slot)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = data
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw locked }
    }
    func load(_ slot: UUID) throws -> Data {
        var item = query(slot)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { throw locked }
        return data
    }
    func remove(_ slot: UUID) throws {
        let result = SecItemDelete(query(slot) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw locked }
    }
}

// The outbox lives in the app's private container, outside the share extension
// and iCloud backup. The pairing secret only goes in ThisDeviceOnly Keychain.
struct MacOutbox: Sendable {
    let root: URL
    let keys: any MacKeys
    private var profile: URL { root.appendingPathComponent("destination.json") }
    private var fm: FileManager { .default }
    var paired: Bool { fm.fileExists(atPath: profile.path) }

    func destination() throws -> MacWire.Destination {
        guard paired else { throw PaperError("Pair a Mac first.") }
        return try JSONDecoder().decode(MacWire.Destination.self, from: Data(contentsOf: profile))
    }
    func pair(_ text: String) throws {
        var (next, key) = try MacWire.Destination.scan(text)
        defer { key.resetBytes(in: 0..<key.count) }
        if paired {
            var previous = try destination()
            guard previous.serviceID == next.serviceID, try keys.load(previous.slot) == key else {
                throw PaperError("Forget the previous Mac before pairing a different one.")
            }
            previous.host = next.host
            next = previous
        } else {
            var folder = root
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            try keys.add(key, slot: next.slot)
        }
        do { try JSONEncoder().encode(next).write(to: profile, options: .atomic) }
        catch {
            if !paired { try? keys.remove(next.slot) }
            throw error
        }
    }

    func forget() throws {
        let current = try destination()
        try keys.remove(current.slot)
        try fm.removeItem(at: root)
    }

    func entries() throws -> [URL] {
        let prefix = try destination().slot.uuidString + "_"
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "box" && $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func enqueue(_ idea: Idea) throws {
        let mac = try destination()
        guard try entries().count < 100 else { throw PaperError("Send queued ideas before adding more.") }
        let id = UUID()
        let key = try keys.load(mac.slot)
        let frame = try MacWire.seal(idea, id: id, key: SymmetricKey(data: key))
        let stamp = UInt64(Date().timeIntervalSince1970 * 1000)
        let name = "\(mac.slot.uuidString)_\(stamp)_\(id.uuidString).box"
        try frame.write(to: root.appendingPathComponent(name), options: .atomic)
    }

    typealias Reply = (receipt: Data, host: String)
    typealias Exchange = @Sendable (MacWire.Destination, Data) async throws -> Reply

    func flush(using exchange: Exchange) async throws -> String {
        var mac = try destination()
        let key = try SymmetricKey(data: keys.load(mac.slot))
        let messages = try entries()
        guard !messages.isEmpty else { return "" }
        for url in messages {
            guard let name = url.deletingPathExtension().lastPathComponent.split(separator: "_").last,
                  let id = UUID(uuidString: String(name)) else { throw MacWire.unavailable }
            let frame = try Data(contentsOf: url)
            guard (28...MacWire.maxFrame).contains(frame.count) else { throw MacWire.unavailable }
            do {
                let reply = try await exchange(mac, frame)
                try MacWire.verify(reply.receipt, id: id, key: key)
                // Cache an address change only after authenticating the answer.
                // Failure to cache must not invalidate a real saved receipt.
                if reply.host != mac.host, MacWire.local(reply.host) {
                    mac.host = reply.host
                    try? JSONEncoder().encode(mac).write(to: profile, options: .atomic)
                }
            } catch { throw MacWire.unavailable }
            // A dropped, invalid, or mismatched receipt never removes the copy.
            try fm.removeItem(at: url)
        }
        return messages.count == 1 ? "Saved in your Mac inbox." : "\(messages.count) ideas saved in your Mac inbox."
    }
}

// Resolve the paired service after a network change. Validate the announced
// port and address *before* opening a socket, just like the scanned address.
@MainActor private final class MacDiscovery: NSObject, @MainActor NetServiceDelegate {
    private var service: NetService?
    private var continuation: CheckedContinuation<String?, Never>?

    func resolve(_ id: String) async -> String? {
        let name = "Someplace-" + id.prefix(12)
        let request = NetService(domain: "local.", type: "_someplace._tcp.", name: String(name))
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            service = request
            request.delegate = self
            request.resolve(withTimeout: 4)
            // NetService holds its delegate weakly. Retain this resolver until
            // completion and bound the wait even if iOS skips the callback.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [self] in
                if self.continuation != nil { finish(nil) }
            }
        }
    }
    private func finish(_ result: String?) {
        service?.delegate = nil
        service?.stop()
        service = nil
        continuation?.resume(returning: result)
        continuation = nil
    }
    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        finish(nil)
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port == Int(MacWire.port.rawValue) else { finish(nil); return }
        for data in sender.addresses ?? [] where data.count >= MemoryLayout<sockaddr_in>.size {
            let address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard address.sin_family == UInt8(AF_INET) else { continue }
            var ip = address.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ip, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let host = String(cString: buffer)
            if MacWire.onLink(host) { finish(host); return }
        }
        finish(nil)
    }
}

// State transitions, timeout and TCP callbacks are serialized on one queue.
// There is a single overall deadline even for a peer that never reads a byte.
final class MacSocket: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "Someplace.MacSender.TCP", qos: .userInitiated)
    private var waiting: CheckedContinuation<Data, Error>?
    private var sent = false
    private let deadline: TimeInterval

    init(connection: NWConnection, deadline: TimeInterval = 8) {
        self.connection = connection
        self.deadline = deadline
    }

    static func exchange(_ mac: MacWire.Destination, frame: Data) async throws -> MacOutbox.Reply {
        if let response = try? await send(to: mac.host, frame: frame) { return (response, mac.host) }
        guard let host = await MacDiscovery().resolve(mac.serviceID) else { throw MacWire.unavailable }
        return (try await send(to: host, frame: frame), host)
    }

    private static func send(to host: String, frame: Data) async throws -> Data {
        guard MacWire.onLink(host), let ip = IPv4Address(host) else { throw MacWire.unavailable }
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .wifi
        parameters.preferNoProxies = true
        let socket = NWConnection(host: .ipv4(ip), port: MacWire.port, using: parameters)
        return try await MacSocket(connection: socket).request(frame)
    }

    func request(_ frame: Data) async throws -> Data {
        guard (28...MacWire.maxFrame).contains(frame.count) else { throw MacWire.unavailable }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                waiting = continuation
                queue.asyncAfter(deadline: .now() + deadline) { [weak self] in self?.finish(nil) }
                connection.stateUpdateHandler = { [self] state in
                    switch state {
                    case .ready where !sent:
                        sent = true
                        var count = UInt32(frame.count).bigEndian
                        let packet = withUnsafeBytes(of: &count) { Data($0) } + frame
                        connection.send(content: packet, completion: .contentProcessed { [self] error in
                            if error != nil { finish(nil); return }
                            readHeader()
                        })
                    case .failed, .cancelled: finish(nil)
                    default: break
                    }
                }
                connection.start(queue: queue)
            }
        }
    }

    private func readHeader() {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [self] data, _, _, error in
            guard error == nil, let data, data.count == 4 else { finish(nil); return }
            let length = data.reduce(0) { $0 * 256 + Int($1) }
            guard (28...4096).contains(length) else { finish(nil); return }
            connection.receive(minimumIncompleteLength: length, maximumLength: length) { [self] reply, _, _, error in
                finish(error == nil && reply?.count == length ? reply : nil)
            }
        }
    }
    private func finish(_ data: Data?) {
        guard let continuation = waiting else { return }
        waiting = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        if let data { continuation.resume(returning: data) }
        else { continuation.resume(throwing: MacWire.unavailable) }
    }
}

// A single shared model prevents a foreground retry and a manual send racing.
// The notebook and the share extension never implicitly enqueue any content.
@MainActor final class MacSender: ObservableObject {
    @Published private(set) var paired: Bool
    @Published private(set) var pending: Int
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    private let outbox: MacOutbox
    private let exchange: MacOutbox.Exchange

    convenience init() {
        let root = URL.applicationSupportDirectory.appendingPathComponent("MacOutbox-v1", isDirectory: true)
        self.init(outbox: MacOutbox(root: root, keys: MacKeychain())) { mac, frame in
            try await MacSocket.exchange(mac, frame: frame)
        }
    }

    init(outbox: MacOutbox, exchange: @escaping MacOutbox.Exchange) {
        self.outbox = outbox
        self.exchange = exchange
        paired = outbox.paired
        pending = (try? outbox.entries().count) ?? 0
    }

    func pair(_ code: String) {
        perform("Pairing…") { box, _ in
            try box.pair(code)
            return "Mac paired."
        }
    }

    func forget() {
        perform("Forgetting Mac…") { box, _ in
            try box.forget()
            return "Mac forgotten. Your notebook is unchanged."
        }
    }

    func send(_ idea: Idea) {
        perform("Sending to Mac…") { box, exchange in
            try box.enqueue(idea)
            return try await box.flush(using: exchange)
        }
    }

    func retry() {
        guard paired, pending > 0 else { return }
        perform("Retrying delivery…") { box, exchange in try await box.flush(using: exchange) }
    }

    private func perform(_ message: String, _ work: @escaping @Sendable (MacOutbox, MacOutbox.Exchange) async throws -> String) {
        guard !busy else { return }
        busy = true
        status = message
        let job = Task.detached(priority: .userInitiated) { [outbox, exchange] in
            let result: String
            do { result = try await work(outbox, exchange) }
            catch let error as PaperError { result = error.message }
            catch { result = "Couldn’t update the Mac outbox. Check this device’s storage and try again." }
            return (outbox.paired, (try? outbox.entries().count) ?? 0, result)
        }
        Task {
            (paired, pending, status) = await job.value
            busy = false
        }
    }
}
