import AVFoundation
import Speech
import SwiftUI

final class Voice: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published var status = ""
    @Published var busy = false
    @Published var recording = false
    @Published var seconds = 0
    @Published var saved: String?
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var token = UUID()
    static var languages: [String] {
        SFSpeechRecognizer.supportedLocales().map(\.identifier).sorted()
    }
    func begin(_ url: URL) {
        guard !busy else { return }
        busy = true
        status = "Waiting for microphone access…"
        Task { @MainActor in
            guard await AVAudioApplication.requestRecordPermission() else {
                self.status = "Enable Microphone in Settings to record."
                self.busy = false
                return
            }
            guard UIApplication.shared.applicationState == .active else {
                self.busy = false
                self.status = "Tap Speak to try again."
                return
            }
            do {
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(
                    .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
                try audio.setActive(true)
                let r = try AVAudioRecorder(
                    url: url,
                    settings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ])
                self.recorder = r
                r.delegate = self
                guard r.record(forDuration: 55) else { throw PaperError("Couldn’t start the microphone.") }
                self.seconds = 0
                self.status = "Recording your note…"
                self.recording = true
                self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    self?.seconds = Int(r.currentTime)
                }
            } catch {
                self.end()
                self.status = error.localizedDescription
            }
        }
    }
    func stop() { recorder?.stop() }
    private func end() {
        timer?.invalidate()
        timer = nil
        recording = false
        busy = false
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        end()
        status = "Audio encoding failed. Please record again."
    }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        end()
        guard flag, ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 else {
            status = "Couldn’t save an audio note."
            return
        }
        status = "Audio saved."
        saved = url.lastPathComponent
    }
    func transcribe(_ url: URL, locale: String, append: @escaping (String) -> Void) {
        guard !busy else { return }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: locale)), r.supportsOnDeviceRecognition else {
            status =
                "Audio saved. On-device speech is unavailable for this language. Choose another language to retry."
            return
        }
        busy = true
        status = "Transcribing on this iPhone…"
        recognizer = r
        let id = UUID()
        token = id
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                guard auth == .authorized, r.supportsOnDeviceRecognition else {
                    self.status = "Audio saved. Enable Speech Recognition in Settings or choose another language."
                    self.busy = false
                    return
                }
                let request = SFSpeechURLRecognitionRequest(url: url)
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = false
                request.addsPunctuation = true
                self.task = r.recognitionTask(with: request) { [weak self] result, error in
                    DispatchQueue.main.async {
                        guard let self, self.token == id, error != nil || result?.isFinal == true else { return }
                        self.token = UUID()
                        self.busy = false
                        self.task = nil
                        if let text = result?.bestTranscription.formattedString, !text.isEmpty {
                            append(text)
                            self.status = "Transcript added. The audio is saved too."
                        } else {
                            self.status = "Audio saved. No transcript was available. You can retry."
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 65) { [weak self] in
                    guard let self, self.token == id else { return }
                    self.token = UUID()
                    self.task?.cancel()
                    self.task = nil
                    self.busy = false
                    self.status = "Audio saved. Transcription timed out."
                }
            }
        }
    }
}
final class Camera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum Phase { case off, opening, ready, starting, recording, finishing, closing }
    @Published private(set) var phase = Phase.off
    @Published private(set) var session: AVCaptureSession?
    @Published var status = ""
    @Published var front = true
    @Published private(set) var zoom = 1.0
    @Published private(set) var zoomOptions: [Double] = []
    @Published private(set) var quality = ""
    static let presets: [(String, AVCaptureSession.Preset)] = [
        ("4K", .hd4K3840x2160), ("1080p", .hd1920x1080), ("720p", .hd1280x720),
    ]
    private static func multiplier(_ camera: AVCaptureDevice) -> Double {
        if #available(iOS 18.0, *), camera.displayVideoZoomFactorMultiplier > 0 {
            return camera.displayVideoZoomFactorMultiplier
        }
        if camera.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
            let first = camera.virtualDeviceSwitchOverVideoZoomFactors.first, first.doubleValue > 0
        {
            return 1 / first.doubleValue
        }
        return 1
    }
    private static func applyZoom(_ factor: Double, to camera: AVCaptureDevice) throws -> Double {
        try camera.lockForConfiguration()
        defer { camera.unlockForConfiguration() }
        let scale = multiplier(camera)
        let limit = min(camera.activeFormat.videoMaxZoomFactor, camera.maxAvailableVideoZoomFactor)
        camera.videoZoomFactor = min(limit, max(camera.minAvailableVideoZoomFactor, factor / scale))
        return camera.videoZoomFactor * scale
    }
    var onStart: () -> Void = {}
    var onStop: () -> Void = {}
    var onSave: (String) -> Void = { _ in }
    private let queue = DispatchQueue(label: "paper.camera")
    private var output: AVCaptureMovieFileOutput?
    private var device: AVCaptureDevice?
    private var shutdown = false
    private var request = UUID()
    private var observers = [NSObjectProtocol]()
    override init() {
        super.init()
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] n in
                    guard let session = n.object as? AVCaptureSession else { return }
                    DispatchQueue.main.async {
                        guard let self, self.session === session else { return }
                        self.status = "Camera interrupted."
                        self.close()
                    }
                })
        }
    }
    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
    var locked: Bool { phase == .starting || phase == .recording || phase == .finishing }
    func open(preferred: String) {
        guard phase == .off else { return }
        shutdown = false
        status = ""
        phase = .opening
        zoom = 1
        let id = UUID()
        request = id
        let position: AVCaptureDevice.Position = front ? .front : .back
        Task { @MainActor in
            let video = await AVCaptureDevice.requestAccess(for: .video)
            guard self.request == id else { return }
            let audio = await AVCaptureDevice.requestAccess(for: .audio)
            guard self.request == id else { return }
            guard video && audio else {
                self.status = "Enable camera and microphone in Settings to film."
                self.phase = .off
                return
            }
            guard UIApplication.shared.applicationState == .active else {
                self.phase = .off
                return
            }
            self.configure(position, id, preferred)
        }
    }
    private func configure(_ position: AVCaptureDevice.Position, _ id: UUID, _ preferred: String) {
        queue.async {
            let s = AVCaptureSession()
            do {
                let options: [AVCaptureDevice.DeviceType] =
                    position == .back
                    ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
                    : [.builtInWideAngleCamera]
                let cameras = AVCaptureDevice.DiscoverySession(
                    deviceTypes: options, mediaType: .video, position: position)
                guard let camera = cameras.devices.first, let mic = AVCaptureDevice.default(for: .audio) else {
                    throw PaperError("Use an iPhone with a camera and microphone to record.")
                }
                for device in [camera, mic] {
                    let input = try AVCaptureDeviceInput(device: device)
                    guard s.canAddInput(input) else { throw PaperError("Couldn’t connect your inputs.") }
                    s.addInput(input)
                }
                let out = AVCaptureMovieFileOutput()
                guard s.canAddOutput(out) else { throw PaperError("Cannot record video on this device.") }
                s.addOutput(out)
                let start = Self.presets.firstIndex(where: { $0.0 == preferred }) ?? 1
                let supported = Self.presets.dropFirst(start).first(where: { s.canSetSessionPreset($0.1) })
                if let supported { s.sessionPreset = supported.1 }
                let quality = supported?.0 ?? "Automatic"
                if let connection = out.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
                out.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
                s.startRunning()
                guard s.isRunning else { throw PaperError("Camera unavailable. Try again.") }
                let scale = Self.multiplier(camera)
                let value = (try? Self.applyZoom(1, to: camera)) ?? camera.videoZoomFactor * scale
                let choices = [0.5, 1.0, 1.5, 2.0, 3.0].filter {
                    $0 >= camera.minAvailableVideoZoomFactor * scale
                        && $0 <= camera.maxAvailableVideoZoomFactor * scale
                }
                DispatchQueue.main.async {
                    guard id == self.request else {
                        self.queue.async { s.stopRunning() }
                        return
                    }
                    self.zoom = value
                    self.zoomOptions = choices
                    self.quality = quality
                    if preferred != quality {
                        self.status = "Using " + quality + ". " + preferred + " is unavailable on this camera."
                    }
                    self.device = camera
                    self.output = out
                    self.session = s
                    self.phase = .ready
                }
            } catch {
                DispatchQueue.main.async {
                    if id == self.request {
                        self.status = error.localizedDescription
                        self.phase = .off
                    }
                }
            }
        }
    }
    func setZoom(_ factor: Double) {
        guard phase == .ready, let camera = device else { return }
        queue.async {
            do {
                let actual = try Self.applyZoom(factor, to: camera)
                DispatchQueue.main.async { if self.device === camera { self.zoom = actual } }
            } catch { DispatchQueue.main.async { self.status = "Zoom unavailable." } }
        }
    }
    func close() {
        if locked {
            shutdown = true
            stop()
            return
        }
        if phase == .opening {
            request = UUID()
            phase = .off
            return
        }
        guard phase == .ready, let s = session else { return }
        phase = .closing
        queue.async {
            s.stopRunning()
            DispatchQueue.main.async {
                self.device = nil
                self.output = nil
                self.session = nil
                self.phase = .off
            }
        }
    }
    func record(_ folder: URL) {
        guard phase == .ready, let output else { return }
        let url = folder.appendingPathComponent(UUID().uuidString + ".mov")
        status = ""
        phase = .starting
        queue.async { output.startRecording(to: url, recordingDelegate: self) }
    }
    func stop() {
        guard let output, phase == .recording || phase == .starting else { return }
        let live = phase == .recording
        phase = .finishing
        if live { queue.async { output.stopRecording() } }
    }
    func fileOutput(
        _ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]
    ) {
        DispatchQueue.main.async {
            guard self.output === output else { return }
            if self.phase == .finishing {
                self.queue.async { output.stopRecording() }
                return
            }
            self.phase = .recording
            self.onStart()
        }
    }
    func fileOutput(
        _ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection],
        error: Error?
    ) {
        DispatchQueue.main.async {
            guard self.output === output else { return }
            self.onStop()
            let success =
                error == nil
                || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
            if success, ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 {
                self.onSave(url.lastPathComponent)
                self.status = self.shutdown || error != nil ? "Interrupted. Take saved." : "Take saved."
            } else {
                self.status = "Couldn’t save the take. Check available storage."
            }
            self.phase = .ready
            if self.shutdown { self.close() }
        }
    }
}
