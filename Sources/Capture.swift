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
    enum Phase { case idle, preparing, adjusting, ready, starting, recording, finishing, framing, disconnecting }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var permissionPrompt: String?
    @Published private(set) var cameras = [Device]()
    @Published private(set) var microphones = [Device]()
    private(set) var session: AVCaptureSession?
    @Published private(set) var previewLayer: AVCaptureVideoPreviewLayer?
    @Published private(set) var level: Float = -100
    @Published private(set) var quiet = false
    @Published private(set) var duration = 0
    @Published var issue = ""
    @Published var lastFile: URL?
    @Published private(set) var lastOriginal: URL?
    var onStart: () -> Void = {}
    var onFinish: () -> Void = {}
    var onDisconnect: (() -> Void)?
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
    enum Interruption: String {
        case phone = "iPhone disconnected."
        case camera = "Camera disconnected."
        case microphone = "Microphone disconnected."
        case session = "Capture was interrupted."
    }
    private var interruption: Interruption?
    private var started: Date?
    private var reconnect: ReaderOptions?
    private var authorization: Task<Void, Never>?
    private let requestAccess: (AVMediaType) async -> Bool

    init(defaults: UserDefaults = .standard,
         requestAccess: @escaping (AVMediaType) async -> Bool = { await AVCaptureDevice.requestAccess(for: $0) }) {
        self.requestAccess = requestAccess
        self.defaults = defaults
        preferences = (try? JSONDecoder().decode([String: CameraSettings].self,
            from: defaults.data(forKey: "cameraSettings") ?? Data())) ?? [:]
        super.init()
        refresh()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            })
        }
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard let affected = note.object as? AVCaptureSession else { return }
                DispatchQueue.main.async {
                    guard let self, self.configured, self.session === affected else { return }
                    self.interrupt(self.lostInput ?? .session)
                }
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
        if configured, let lostInput { interrupt(lostInput) }
    }

    private var lostInput: Interruption? {
        guard let lost = inputs.first(where: { !$0.isConnected }) else { return nil }
        guard lost.uniqueID == connectedCamera?.id else { return .microphone }
        return connectedCamera?.continuity == true ? .phone : .camera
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

    func interrupt(_ reason: Interruption) {
        guard configured else { return }
        // A single unplug can also deliver a generic session error.
        if interruption == nil || interruption == .session || reason == .phone {
            interruption = reason
        }
        let detail = locked ? "Finishing your recording…" : "Check your inputs and reconnect."
        issue = (interruption ?? reason).rawValue + " " + detail
        if locked { stop() } else { disconnect() }
    }

    func disconnect(then next: ReaderOptions? = nil) {
        guard !locked, phase != .preparing else { return }
        reconnect = next
        guard phase != .disconnecting, let old = session else { return }
        phase = .disconnecting
        meter?.invalidate()
        meter = nil
        level = -100
        quiet = false
        let layer = previewLayer
        previewLayer = nil
        connectedCamera = nil
        activeMode = nil
        // On macOS stopRunning can synchronously call back to the main thread while
        // holding the session lock. Never detach a preview from SwiftUI teardown.
        queue.async {
            old.stopRunning()
            layer?.session = nil
            DispatchQueue.main.async {
                guard self.session === old else { return }
                self.session = nil
                self.output = nil
                self.inputs = []
                self.phase = .idle
                let next = self.reconnect
                self.reconnect = nil
                if let done = self.onDisconnect {
                    self.onDisconnect = nil
                    done()
                } else if let next {
                    self.prepare(next)
                }
            }
        }
    }

    func cancelPermissionWait() {
        guard phase == .preparing, let authorization else { return }
        authorization.cancel()
        self.authorization = nil
        permissionPrompt = nil
        phase = .idle
    }

    func prepare(_ options: ReaderOptions) {
        guard phase == .idle else { return }
        phase = .preparing
        issue = ""
        authorization = Task { @MainActor in
            let media: [AVMediaType] = options.audioOnly ? [.audio] : [.audio, .video]
            for type in media {
                guard !Task.isCancelled else { return }
                let name = type == .video ? "Camera" : "Microphone"
                self.permissionPrompt = name
                let allowed = await self.requestAccess(type)
                guard !Task.isCancelled else { return }
                self.permissionPrompt = nil
                if !allowed {
                    self.authorization = nil
                    self.phase = .idle
                    self.issue = "Allow \(name) in System Settings → Privacy & Security → \(name), then reconnect."
                    return
                }
            }
            self.authorization = nil
            self.configure(options)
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
                // One layer per session. Moving it between preview surfaces only
                // reparents the CALayer, even while recording or changing format.
                let layer = options.audioOnly ? nil : AVCaptureVideoPreviewLayer(session: capture)
                if let connection = layer?.connection, connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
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
                    self.issue = notice
                    self.attach(session: capture, devices: devices, camera: device, mode: mode, output: sink, preview: layer)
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

    func attach(session: AVCaptureSession, devices: [AVCaptureDevice], camera: Device?, mode: VideoMode?,
                output: AVCaptureFileOutput, preview: AVCaptureVideoPreviewLayer?) {
        dispatchPrecondition(condition: .onQueue(.main))
        precondition(self.session == nil)
        interruption = nil
        inputs = devices
        connectedCamera = camera
        activeMode = mode
        self.output = output
        self.session = session
        previewLayer = preview
        phase = .ready
        startMeter()
    }

    var inputName: String { inputs.map(\.localizedName).joined(separator: "  ·  ") }
    private func startMeter() {
        lastSound = Date()
        meter?.invalidate()
        meter = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, self.phase == .ready || self.phase == .recording, let output = self.output else { return }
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
            queue.async {
                if let audio = output as? AVCaptureAudioFileOutput {
                    audio.startRecording(to: url, outputFileType: .m4a, recordingDelegate: self)
                } else {
                    output.startRecording(to: url, recordingDelegate: self)
                }
            }
        } catch { issue = error.localizedDescription }
    }

    func stop() {
        guard phase == .recording || phase == .starting else { return }
        let started = phase == .recording
        phase = .finishing
        // An early Stop is delivered once the file output acknowledges Start.
        if started, let output { queue.async { output.stopRecording() } }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            guard self.output === output else { return }
            guard self.phase == .starting else {
                if self.phase == .finishing { self.queue.async { output.stopRecording() } }
                return
            }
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
            // The file callback can arrive before the device notification.
            if let lost = self.lostInput { self.interruption = lost }
            let file = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if finished && file?.isRegularFile == true && (file?.fileSize ?? 0) > 0 {
                self.lastFile = fileURL
                self.lastOriginal = nil
                var saved = "Your recording has been saved."
                if let destination = self.cropDestination {
                    self.phase = .framing
                    do {
                        self.lastFile = try await Framing.render(fileURL, zoom: self.takeZoom, destination: destination)
                        self.lastOriginal = fileURL
                    } catch {
                        saved = "Zoom failed. Full take saved in Originals. \(error.localizedDescription)"
                    }
                }
                if let reason = self.interruption {
                    self.issue = reason.rawValue + " " + saved
                } else if let error {
                    self.issue = "Recording ended early. " + saved + " " + error.localizedDescription
                } else if self.cropDestination != nil && self.lastOriginal == nil {
                    self.issue = saved
                }
            } else {
                let prefix = self.interruption.map { $0.rawValue + " " } ?? ""
                self.issue = prefix + "Take couldn’t be saved. " + (error?.localizedDescription ?? "Check your storage.")
            }
            self.phase = .ready
            if self.interruption != nil || self.session?.isRunning != true { self.disconnect() }
        }
    }
}
