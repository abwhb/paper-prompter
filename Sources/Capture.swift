import AVFoundation
import AppKit
import Combine

struct Device: Identifiable, Hashable {
    let id: String
    let name: String
    let modes: [VideoMode]
    let continuity: Bool
    let manualFraming: Bool
    init(_ device: AVCaptureDevice) {
        id = device.uniqueID
        name = device.localizedName
        modes = device.hasMediaType(.video) ? VideoMode.modes(for: device) : []
        continuity = device.isContinuityCamera || device.deviceType == .continuityCamera
        manualFraming = continuity || device.formats.contains { $0.isCenterStageSupported }
    }
}

struct CaptureIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class Capture: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum Phase { case idle, preparing, adjusting, ready, starting, recording, finishing, framing }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var cameras = [Device]()
    @Published private(set) var microphones = [Device]()
    @Published private(set) var session: AVCaptureSession?
    @Published private(set) var level: Float = -100
    @Published private(set) var quiet = false
    @Published private(set) var duration = 0
    @Published var issue = ""
    @Published var lastFile: URL?
    @Published private(set) var lastOriginal: URL?
    var onStart: () -> Void = {}
    var onFinish: () -> Void = {}
    var locked: Bool { phase == .recording || phase == .starting || phase == .finishing || phase == .framing }
    var configured: Bool { phase == .ready || phase == .adjusting || locked }
    var canEditInputs: Bool { phase == .idle || phase == .ready }
    @Published private(set) var connectedCamera: Device?
    @Published private(set) var activeMode: VideoMode?
    @Published private var preferences: [String: CameraSettings]
    private let defaults: UserDefaults
    private var defaultCameraID: String?
    private var takeZoom = 1.0
    private var cropDestination: URL?
    private let queue = DispatchQueue(label: "capture.session", qos: .userInitiated)
    private var output: AVCaptureFileOutput?
    private var inputs = [AVCaptureDevice]()
    private var meter: Timer?
    private var lastSound = Date()
    private var observers = [NSObjectProtocol]()
    private var interrupted = false
    private var started: Date?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = (try? JSONDecoder().decode([String: CameraSettings].self,
            from: defaults.data(forKey: "cameraSettings") ?? Data())) ?? [:]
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
        defaultCameraID = AVCaptureDevice.default(for: .video)?.uniqueID
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera],
            mediaType: .video, position: .unspecified).devices.map(Device.init)
        microphones = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
            mediaType: .audio, position: .unspecified).devices.map(Device.init)
        if configured && inputs.contains(where: { !$0.isConnected }) {
            interrupt("An input disconnected. Check the take and select your devices again.")
        }
    }

    func camera(for id: String) -> Device? {
        connectedCamera ?? cameras.first { $0.id == (id.isEmpty ? defaultCameraID : id) }
    }

    func settings(for device: Device) -> CameraSettings {
        var value = (preferences[device.id] ?? CameraSettings()).resolved(for: device.modes)
        if device.id == connectedCamera?.id, let activeMode { value.mode = activeMode }
        return value
    }

    private func save(_ value: CameraSettings, for device: Device) {
        preferences[device.id] = value
        defaults.set(try? JSONEncoder().encode(preferences), forKey: "cameraSettings")
    }

    var zoom: Double { connectedCamera.map { settings(for: $0).zoom } ?? 1 }

    func setZoom(_ zoom: Double, for device: Device) {
        guard canEditInputs, zoom.isFinite else { return }
        var value = settings(for: device)
        value.zoom = max(1, min(3, zoom))
        save(value, for: device)
    }

    func openCameraControls() {
        guard phase == .ready, let camera = connectedCamera else { return }
        setZoom(1, for: camera)
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }

    func setMode(_ mode: VideoMode, for device: Device) {
        guard canEditInputs, device.modes.contains(mode) else { return }
        var value = settings(for: device)
        value.mode = mode
        guard let session else { save(value, for: device); return }
        guard let camera = inputs.first(where: { $0.uniqueID == device.id && $0.hasMediaType(.video) }) else { return }
        phase = .adjusting
        issue = ""
        queue.async { [value] in
            var problem = ""
            do { try mode.apply(to: camera, session: session) }
            catch { problem = error.localizedDescription }
            let current = VideoMode.current(camera)
            DispatchQueue.main.async { [problem] in
                guard self.session === session, self.phase == .adjusting else { return }
                self.activeMode = current
                self.phase = .ready
                if problem.isEmpty && mode == current { self.save(value, for: device) }
                else { self.issue = problem.isEmpty ? Self.formatWarning(current) : problem }
            }
        }
    }

    private static func formatWarning(_ current: VideoMode) -> String {
        "Camera selected \(current.size.label) at \(current.rateLabel) fps. Check your framing before recording."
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
        connectedCamera = nil
        activeMode = nil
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
        let saved = preferences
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
                let sink: AVCaptureFileOutput = options.audioOnly ? AVCaptureAudioFileOutput() : AVCaptureMovieFileOutput()
                guard capture.canAddOutput(sink) else { throw CaptureIssue(message: "These inputs can’t record together.") }
                capture.addOutput(sink)
                sink.minFreeDiskSpaceLimit = Framing.reserve
                guard sink.connection(with: .audio) != nil, options.audioOnly || sink.connection(with: .video) != nil else {
                    throw CaptureIssue(message: "Missing audio or video connection. Select another device.")
                }
                if let mic = sink as? AVCaptureAudioFileOutput { mic.audioSettings = [AVFormatIDKey: kAudioFormatMPEG4AAC] }
                if let video = sink.connection(with: .video), video.isVideoMirroringSupported {
                    video.automaticallyAdjustsVideoMirroring = false
                    video.isVideoMirrored = false
                }
                let camera = options.audioOnly ? nil : devices.first
                let device = camera.map(Device.init)
                let target = device.flatMap { (saved[$0.id] ?? CameraSettings()).resolved(for: $0.modes).mode }
                var notice = ""
                if let camera, let target {
                    do { try target.apply(to: camera, session: capture) }
                    catch { notice = error.localizedDescription }
                }
                capture.startRunning()
                guard capture.isRunning, devices.allSatisfy(\.isConnected) else {
                    throw CaptureIssue(message: "Couldn’t start the inputs. Reconnect and try again.")
                }
                let mode = camera.map(VideoMode.current)
                if let mode, let target, mode != target { notice = Self.formatWarning(mode) }
                DispatchQueue.main.async { [devices, notice] in
                    self.inputs = devices
                    self.connectedCamera = device
                    self.activeMode = mode
                    self.issue = notice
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
            if let camera = inputs.first(where: { $0.hasMediaType(.video) }), connectedCamera != nil {
                let actual = VideoMode.current(camera)
                if actual != activeMode {
                    activeMode = actual
                    issue = Self.formatWarning(actual)
                    return
                }
            }
            takeZoom = zoom
            let recordingFolder = takeZoom > 1 ? folder.appendingPathComponent("Originals") : folder
            let url = try Self.newURL(folder: recordingFolder, hook: hook, audioOnly: output is AVCaptureAudioFileOutput)
            try Framing.checkSpace(in: recordingFolder)
            cropDestination = takeZoom > 1 ? folder.appendingPathComponent(url.lastPathComponent) : nil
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
        Task { @MainActor in
            guard self.output === output else { return }
            self.started = nil
            let finished = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
            self.onFinish()
            if finished && FileManager.default.fileExists(atPath: fileURL.path) {
                if let error { self.issue = "Recording ended early. \(error.localizedDescription)" }
                self.lastFile = fileURL
                self.lastOriginal = nil
                if let destination = self.cropDestination {
                    self.phase = .framing
                    do {
                        self.lastFile = try await Framing.render(fileURL, zoom: self.takeZoom, destination: destination)
                        self.lastOriginal = fileURL
                    } catch {
                        self.issue = "Zoom failed. Full take saved in Originals. \(error.localizedDescription)"
                    }
                }
            } else { self.issue = "Take couldn’t be saved. " + (error?.localizedDescription ?? "Check your storage.") }
            self.phase = .ready
            if self.interrupted || self.session?.isRunning != true { self.disconnect() }
        }
    }
}
