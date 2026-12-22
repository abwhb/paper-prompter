import AVFoundation
import AppKit
import Combine

struct Device: Identifiable, Hashable {
    let id: String
    let name: String
    init(_ device: AVCaptureDevice) {
        id = device.uniqueID
        name = device.localizedName
    }
}

struct CaptureIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class Capture: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum Phase { case idle, preparing, ready, starting, recording, finishing }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var cameras = [Device]()
    @Published private(set) var microphones = [Device]()
    @Published private(set) var session: AVCaptureSession?
    @Published private(set) var level: Float = -100
    @Published private(set) var quiet = false
    @Published private(set) var duration = 0
    @Published var issue = ""
    @Published var lastFile: URL?
    var onStart: () -> Void = {}
    var onFinish: () -> Void = {}
    var locked: Bool { phase == .recording || phase == .starting || phase == .finishing }
    var configured: Bool { phase == .ready || locked }
    private let queue = DispatchQueue(label: "capture.session", qos: .userInitiated)
    private var output: AVCaptureFileOutput?
    private var inputs = [AVCaptureDevice]()
    private var meter: Timer?
    private var lastSound = Date()
    private var observers = [NSObjectProtocol]()
    private var interrupted = false
    private var started: Date?

    override init() {
        super.init()
        refresh()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let current = self.session, current === (note.object as? AVCaptureSession) else { return }
                self.interrupt("Capture was interrupted. Check your devices and reconnect.")
            })
        }
    }
    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func refresh() {
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera],
            mediaType: .video, position: .unspecified).devices.map(Device.init)
        microphones = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
            mediaType: .audio, position: .unspecified).devices.map(Device.init)
        if configured && inputs.contains(where: { !$0.isConnected }) {
            interrupt("An input disconnected. Check the take and select your devices again.")
        }
    }

    private func interrupt(_ message: String) {
        issue = message
        interrupted = true
        if locked { stop() } else { disconnect() }
    }

    func disconnect() {
        guard !locked, phase != .preparing else { return }
        meter?.invalidate()
        meter = nil
        level = -100
        quiet = false
        let old = session
        session = nil
        output = nil
        inputs = []
        phase = .idle
        if let old { queue.async { old.stopRunning() } }
    }

    private static func access(_ media: AVMediaType) async throws {
        let allowed = await AVCaptureDevice.requestAccess(for: media)
        if !allowed {
            let name = media == .video ? "Camera" : "Microphone"
            throw CaptureIssue(message: "Allow \(name) in System Settings → Privacy & Security → \(name), then reconnect.")
        }
    }

    func prepare(_ options: ReaderOptions) {
        guard phase == .idle else { return }
        phase = .preparing
        issue = ""
        interrupted = false
        Task { @MainActor in
            do {
                try await Self.access(.audio)
                if !options.audioOnly { try await Self.access(.video) }
                self.configure(options)
            } catch {
                self.phase = .idle
                self.issue = error.localizedDescription
            }
        }
    }

    private func configure(_ options: ReaderOptions) {
        queue.async {
            let capture = AVCaptureSession()
            do {
                var devices = [AVCaptureDevice]()
                func add(_ id: String, _ type: AVMediaType) throws {
                    guard let device = (id.isEmpty ? AVCaptureDevice.default(for: type) : AVCaptureDevice(uniqueID: id)),
                          device.hasMediaType(type), device.isConnected else {
                        throw CaptureIssue(message: "Selected \(type == .video ? "camera" : "microphone") is unavailable. Pick another input.")
                    }
                    let input = try AVCaptureDeviceInput(device: device)
                    guard capture.canAddInput(input) else { throw CaptureIssue(message: "Can’t use \(device.localizedName). Close other capture apps and try again.") }
                    capture.addInput(input)
                    devices.append(device)
                }
                if !options.audioOnly { try add(options.camera, .video) }
                try add(options.microphone, .audio)
                if !options.audioOnly && capture.canSetSessionPreset(.hd1920x1080) { capture.sessionPreset = .hd1920x1080 }
                let sink: AVCaptureFileOutput = options.audioOnly ? AVCaptureAudioFileOutput() : AVCaptureMovieFileOutput()
                guard capture.canAddOutput(sink) else { throw CaptureIssue(message: "These inputs can’t record together.") }
                capture.addOutput(sink)
                sink.minFreeDiskSpaceLimit = 100 * 1024 * 1024
                guard sink.connection(with: .audio) != nil, options.audioOnly || sink.connection(with: .video) != nil else {
                    throw CaptureIssue(message: "Missing audio or video connection. Select another device.")
                }
                if let mic = sink as? AVCaptureAudioFileOutput { mic.audioSettings = [AVFormatIDKey: kAudioFormatMPEG4AAC] }
                capture.startRunning()
                guard capture.isRunning, devices.allSatisfy(\.isConnected) else {
                    throw CaptureIssue(message: "Couldn’t start the inputs. Reconnect and try again.")
                }
                DispatchQueue.main.async { [devices] in
                    self.inputs = devices
                    self.output = sink
                    self.session = capture
                    self.phase = .ready
                    self.startMeter()
                }
            } catch {
                if capture.isRunning { capture.stopRunning() }
                DispatchQueue.main.async {
                    self.issue = error.localizedDescription
                    self.phase = .idle
                }
            }
        }
    }

    var inputName: String { inputs.map(\.localizedName).joined(separator: "  ·  ") }
    private func startMeter() {
        lastSound = Date()
        meter?.invalidate()
        meter = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let output = self.output else { return }
            let power = output.connection(with: .audio)?.audioChannels.map(\.averagePowerLevel).max() ?? -100
            self.level = power.isFinite ? max(-100, min(0, power)) : -100
            if self.level > -55 { self.lastSound = Date() }
            self.quiet = Date().timeIntervalSince(self.lastSound) > 3
            if self.phase == .recording, let start = self.started { self.duration = Int(Date().timeIntervalSince(start)) }
        }
    }

    static func newURL(folder: URL, hook: String, audioOnly: Bool) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let clean = hook.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
        let tag = String(clean.prefix(30))
        let name = "Take-\(formatter.string(from: Date()))-\(tag.isEmpty ? "Script" : tag)-\(UUID().uuidString.prefix(6))"
        return folder.appendingPathComponent(name).appendingPathExtension(audioOnly ? "m4a" : "mov")
    }

    func record(folder: URL, hook: String) {
        guard phase == .ready, let output, session?.isRunning == true else { return }
        do {
            let url = try Self.newURL(folder: folder, hook: hook, audioOnly: output is AVCaptureAudioFileOutput)
            issue = ""
            duration = 0
            phase = .starting
            if let audio = output as? AVCaptureAudioFileOutput {
                audio.startRecording(to: url, outputFileType: .m4a, recordingDelegate: self)
            } else {
                output.startRecording(to: url, recordingDelegate: self)
            }
        } catch { issue = error.localizedDescription }
    }

    func stop() {
        guard phase == .recording || phase == .starting else { return }
        phase = .finishing
        output?.stopRecording()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            guard self.output === output else { return }
            guard self.phase == .starting else { if self.phase == .finishing { output.stopRecording() }; return }
            self.phase = .recording
            self.started = Date()
            self.onStart()
        }
    }
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo fileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async {
            guard self.output === output else { return }
            self.started = nil
            self.phase = .ready
            let finished = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
            if finished && FileManager.default.fileExists(atPath: fileURL.path) { self.lastFile = fileURL }
            else { self.issue = "Take couldn’t be saved. " + (error?.localizedDescription ?? "Check your storage.") }
            if let error, finished { self.issue = "Recording ended early. \(error.localizedDescription)" }
            if self.interrupted || self.session?.isRunning != true { self.disconnect() }
            self.onFinish()
        }
    }
}
