import Foundation
import CryptoKit
import Network
import Darwin

// Only a private IPv4 address goes into the QR. Avoid VPN and virtual interfaces.
enum LocalAddress {
    static func allowed(_ ip: String) -> Bool {
        let bytes = ip.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard bytes.count == 4, bytes.map({ String($0) }).joined(separator: ".") == ip else { return false }
        switch (bytes[0], bytes[1]) {
        case (10, _), (172, 16...31), (192, 168), (169, 254): return true
        default: return false
        }
    }
    static func all() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        var result = [String]()
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let item = ptr.pointee
            guard let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  (Int32(item.ifa_flags) & IFF_UP) != 0,
                  String(cString: item.ifa_name).hasPrefix("en") else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buffer)
                if allowed(ip) && !result.contains(ip) { result.append(ip) }
            }
        }
        return result
    }
}

struct PhonePair: Codable {
    let id: UUID
    let key: Data
    init() {
        id = UUID()
        key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }
    var identifier: String { id.uuidString.lowercased().replacingOccurrences(of: "-", with: "") }
    var service: String { "Someplace-" + identifier.prefix(12) }
    func code(_ ip: String) -> String {
        "SP1|\(ip)|\(identifier)|" + key.map { String(format: "%02x", $0) }.joined()
    }
}

struct PhoneNote: Codable, Identifiable, Equatable {
    let version: Int
    let id: UUID
    let title, source, notes, script: String

    var readable: String { script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? notes : script }
    var label: String {
        for field in [title, notes, script, source] {
            let trimmed = field.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return String(trimmed.prefix(85).prefix(while: { !$0.isNewline })) }
        }
        return "Idea"
    }
    var brief: String {
        [title, source, notes, script].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
    }
    func validate() throws {
        guard version == 1, title.utf8.count <= 2048, source.utf8.count <= 8192,
              notes.utf8.count <= 524288, script.utf8.count <= 524288,
              ![title, source, notes, script].contains(where: { $0.contains("\0") }),
              [source, notes, script].contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw TransferIssue.invalid }
        if !source.isEmpty {
            guard let url = URLComponents(string: source), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
                  source.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
            else { throw TransferIssue.invalid }
        }
    }
}

enum TransferIssue: Error { case invalid, conflict, full }
enum PhoneWire {
    static let maxFrame = 1 << 20
    static let send = Data("someplace-send-v1".utf8)
    static let ack = Data("someplace-ack-v1".utf8)
    static func open(_ data: Data, _ pair: PhonePair) throws -> PhoneNote {
        guard (28...maxFrame).contains(data.count), pair.key.count == 32 else { throw TransferIssue.invalid }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: pair.key),
                                     authenticating: send)
        let note = try JSONDecoder().decode(PhoneNote.self, from: plain)
        try note.validate()
        return note
    }
    static func receipt(for id: UUID, pair: PhonePair) throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "id": id.uuidString.lowercased(), "status": "saved"])
        guard let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: pair.key), authenticating: ack).combined
        else { throw TransferIssue.invalid }
        var n = UInt32(sealed.count).bigEndian
        return withUnsafeBytes(of: &n) { Data($0) } + sealed
    }
}

// Every operation runs on the receiver's serial queue. A forgotten item keeps only
// its UUID, so a late retry cannot resurrect a note the user removed.
struct PhoneStore {
    let root: URL
    private let fm = FileManager.default
    private var pairingURL: URL { root.appendingPathComponent("pairing.json") }
    private func path(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".idea") }
    private func prepare() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    func pairing() throws -> PhonePair? {
        guard fm.fileExists(atPath: pairingURL.path) else { return nil }
        let pair = try JSONDecoder().decode(PhonePair.self, from: Data(contentsOf: pairingURL))
        guard pair.key.count == 32 else { throw TransferIssue.invalid }
        return pair
    }
    func enable() throws -> PhonePair {
        try prepare()
        if let pair = try pairing() { return pair }
        let pair = PhonePair()
        try JSONEncoder().encode(pair).write(to: pairingURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pairingURL.path)
        return pair
    }
    func disable() throws {
        if fm.fileExists(atPath: pairingURL.path) { try fm.removeItem(at: pairingURL) }
    }
    private func files() throws -> [URL] {
        guard fm.fileExists(atPath: root.path) else { return [] }
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                          options: .skipsHiddenFiles).filter { $0.pathExtension == "idea" }
    }
    func load() throws -> [PhoneNote] {
        let urls = try files().map { ($0, try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) }
        return urls.sorted { $0.1 > $1.1 }.compactMap { url, _ in
            guard let data = try? Data(contentsOf: url), !data.isEmpty,
                  let note = try? JSONDecoder().decode(PhoneNote.self, from: data),
                  note.id.uuidString == url.deletingPathExtension().lastPathComponent,
                  (try? note.validate()) != nil else { return nil }
            return note
        }
    }
    func remove(_ id: UUID) throws { try Data().write(to: path(id), options: .atomic) }
    func insert(_ note: PhoneNote) throws -> Bool {
        try note.validate()
        try prepare()
        let url = path(note.id)
        if fm.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            if data.isEmpty { return false }
            guard try JSONDecoder().decode(PhoneNote.self, from: data) == note else { throw TransferIssue.conflict }
            return false
        }
        let encoded = try JSONEncoder().encode(note)
        let used = try files().reduce(0) { $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        guard used + encoded.count <= 64 * 1024 * 1024 else { throw TransferIssue.full }
        try encoded.write(to: url, options: .atomic)
        return true
    }
}

final class PhoneServer {
    static let port: UInt16 = 48571
    let queue = DispatchQueue(label: "Someplace.inbox", qos: .utility)
    let store: PhoneStore
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    var onStatus: ((String) -> Void)?
    var onInsert: ((PhoneNote) -> Void)?
    init(root: URL) { store = PhoneStore(root: root) }

    // All lifecycle transitions, validation, and saves are serialized, including unpair.
    func stop() {
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
    }
    func start(_ pair: PhonePair, loopbackTest: ((UInt16) -> Void)? = nil) throws {
        stop()
        let params = NWParameters.tcp
        params.acceptLocalOnly = true
        if loopbackTest != nil { params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) }
        let server = try NWListener(using: params, on: loopbackTest == nil ? NWEndpoint.Port(rawValue: Self.port)! : .any)
        listener = server
        if loopbackTest == nil { server.service = .init(name: pair.service, type: "_someplace._tcp") }
        server.stateUpdateHandler = { [weak self, weak server] state in
            guard let self, let server, self.listener === server else { return }
            switch state {
            case .ready:
                self.onStatus?("Ready on this network")
                if let port = server.port { loopbackTest?(port.rawValue) }
            case .failed(let error):
                self.onStatus?("Can’t receive. Check Local Network access and retry. \(error.localizedDescription)")
                self.stop()
            case .waiting: self.onStatus?("Waiting for local network access")
            default: break
            }
        }
        server.newConnectionHandler = { [weak self, weak server] connection in
            guard let self, let server, self.listener === server, self.connections.count < 8,
                  case .hostPort(let host, _) = connection.endpoint else { connection.cancel(); return }
            let address = String(describing: host).replacingOccurrences(of: "::ffff:", with: "")
                .components(separatedBy: "%")[0]
            guard loopbackTest != nil ? address == "127.0.0.1" : LocalAddress.allowed(address)
            else { connection.cancel(); return }
            self.receive(connection, pair: pair)
        }
        server.start(queue: queue)
    }
    private func finish(_ connection: NWConnection) {
        connections[ObjectIdentifier(connection)] = nil
        connection.cancel()
    }
    private func receive(_ connection: NWConnection, pair: PhonePair) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 12) { [weak self, weak connection] in
            if let connection { self?.finish(connection) }
        }
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] header, _, _, error in
            guard let self, self.connections[id] != nil else { return }
            guard error == nil, let header, header.count == 4 else { self.finish(connection); return }
            let size = header.reduce(0) { $0 * 256 + Int($1) }
            guard (28...PhoneWire.maxFrame).contains(size) else { self.finish(connection); return }
            connection.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, _, error in
                guard let self, self.connections[id] != nil else { return }
                guard error == nil, let data, data.count == size,
                      let note = try? PhoneWire.open(data, pair) else { self.finish(connection); return }
                do {
                    if try self.store.insert(note) { self.onInsert?(note) }
                    let receipt = try PhoneWire.receipt(for: note.id, pair: pair)
                    connection.send(content: receipt, completion: .contentProcessed { [weak self] _ in
                        self?.finish(connection)
                    })
                } catch {
                    self.onStatus?("Couldn’t save an idea. Check disk space or remove older items, then retry.")
                    self.finish(connection)
                }
            }
        }
    }
}
