import AVFoundation
import AppKit

// Model the macOS movie output waiting for its main-thread callback in stopRunning.
// This session has no inputs and never requests camera or microphone access.
private final class WaitingSession: AVCaptureSession {
    let entered = DispatchSemaphore(value: 0)
    let resume = DispatchSemaphore(value: 0)
    var stopCount = 0
    var receivedCallback = false
    override func stopRunning() {
        precondition(!Thread.isMainThread)
        stopCount += 1
        entered.signal()
        guard resume.wait(timeout: .now() + 2) == .success else { return }
        let callback = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { callback.signal() }
        receivedCallback = callback.wait(timeout: .now() + 2) == .success
        super.stopRunning()
    }
}

func testShutdown(studio: Studio) {
    let capture = studio.capture
    for i in 0..<6 {
        let session = WaitingSession()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        let sidebar = CameraSurface(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        let reader = CameraSurface(frame: sidebar.bounds)
        let movie = AVCaptureMovieFileOutput()
        capture.attach(session: session, devices: [], camera: nil, mode: .standard, output: movie, preview: layer)
        sidebar.show(layer)
        reader.show(layer)
        sidebar.detach()
        check(layer.session === session && layer.superlayer != nil, "moving preview keeps capture connected")
        if i % 2 == 0 {
            capture.disconnect()
        } else {
            studio.input(\.audioOnly).wrappedValue.toggle()
        }
        check(session.entered.wait(timeout: .now() + 1) == .success, "stop queued")
        reader.detach()
        check(layer.session === session, "SwiftUI teardown must not edit the live graph")
        check(capture.phase == .disconnecting && capture.previewLayer == nil, "pending shutdown")
        check(!capture.canEditInputs && !capture.configured, "no input edits during shutdown")
        capture.prepare(studio.options)
        capture.record(folder: studio.folder, hook: "unused")
        capture.disconnect()
        check(capture.session === session && capture.phase == .disconnecting, "ignore duplicate transitions")
        NotificationCenter.default.post(name: AVCaptureSession.wasInterruptedNotification, object: session)
        session.resume.signal()
        let deadline = Date().addingTimeInterval(3)
        while capture.phase != .idle && Date() < deadline { pump(0.02) }
        check(capture.phase == .idle && capture.session == nil, "disconnect completes")
        check(session.receivedCallback && session.stopCount == 1, "main callback serviced and stop performed once")
        check(layer.session == nil && capture.issue.isEmpty, "late events ignored after clean teardown")
    }
}

// Deliver the file delegate notifications ourselves so the cases where Stop
// arrives before the first sample or a device vanishes are reproducible in CI.
private final class RecordingSession: AVCaptureSession {
    override var isRunning: Bool { true }
    override func stopRunning() {}
}
private final class TestMovie: AVCaptureMovieFileOutput {
    let requested = DispatchSemaphore(value: 0)
    let stopped = DispatchSemaphore(value: 0)
    var file: URL?
    override func startRecording(to outputFileURL: URL, recordingDelegate delegate: AVCaptureFileOutputRecordingDelegate) {
        file = outputFileURL
        requested.signal()
    }
    override func stopRecording() { stopped.signal() }
}

func testRecordingTransitions(studio: Studio, folder: URL) throws {
    let capture = studio.capture
    for early in [false, true] {
        let session = RecordingSession()
        let movie = TestMovie()
        capture.attach(session: session, devices: [], camera: nil, mode: .standard, output: movie, preview: nil)
        capture.record(folder: folder, hook: "fixture")
        check(movie.requested.wait(timeout: .now() + 1) == .success, "start queued")
        check(capture.phase == .starting && capture.locked, "locked before first sample")
        let original = studio.options
        studio.input(\.camera).wrappedValue = "late camera event"
        studio.input(\.microphone).wrappedValue = "late microphone event"
        check(studio.options == original, "ignore delayed picker changes")
        let file = movie.file!
        try Data("test".utf8).write(to: file)
        if early { capture.stop() }
        capture.fileOutput(movie, didStartRecordingTo: file, from: [])
        pump(0.04)
        if !early {
            check(capture.phase == .recording, "recording started")
            capture.disconnect()
            check(capture.phase == .recording, "no teardown while file is open")
            NotificationCenter.default.post(name: AVCaptureSession.wasInterruptedNotification, object: session)
            pump(0.04)
        }
        capture.stop()
        check(movie.stopped.wait(timeout: .now() + 1) == .success, "stop reaches file output")
        check(capture.phase == .finishing && capture.locked, "locked until file finalized")
        check(movie.stopped.wait(timeout: .now() + 0.04) == .timedOut, "no duplicate stop")
        capture.fileOutput(movie, didFinishRecordingTo: file, from: [], error: nil)
        let deadline = Date().addingTimeInterval(2)
        while capture.phase != (early ? .ready : .idle) && Date() < deadline { pump(0.02) }
        check(capture.lastFile == file && !capture.locked, "completed file survives shutdown")
        check(capture.phase == (early ? .ready : .idle), "interruption detaches after file closes")
        capture.disconnect()
        pump(0.1)
        check(capture.phase == .idle && capture.session == nil, "ready to reconnect")
        capture.issue = ""
    }
}

func testSwitching(library: Library, defaults: UserDefaults) throws {
    var requests = [AVMediaType]()
    var pending: CheckedContinuation<Bool, Never>?
    let capture = Capture(defaults: defaults, requestAccess: { media in
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                requests.append(media)
                pending = continuation
            }
        }
    })
    let studio = try Studio(library: library, defaults: defaults, capture: capture)
    studio.options.audioOnly = false
    for key in [\ReaderOptions.camera, \ReaderOptions.microphone] {
        let session = WaitingSession()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        capture.attach(session: session, devices: [], camera: nil, mode: .standard,
                       output: AVCaptureMovieFileOutput(), preview: layer)
        let id = UUID().uuidString
        studio.input(key).wrappedValue = id
        check(session.entered.wait(timeout: .now() + 1) == .success, "switch requests shutdown")
        studio.input(key).wrappedValue = "second menu event"
        check(studio.options[keyPath: key] == id && capture.phase == .disconnecting, "one switch at a time")
        check(pending == nil && requests.isEmpty, "no new access while old session is stopping")
        session.resume.signal()
        let deadline = Date().addingTimeInterval(2)
        while pending == nil && Date() < deadline { pump(0.02) }
        check(session.receivedCallback && layer.session == nil, "preview releases before switching")
        check(capture.phase == .preparing && requests == [.audio], "one reconnect after stop")
        check(capture.permissionPrompt == "Microphone", "permission wait is visible")
        capture.cancelPermissionWait()
        pending?.resume(returning: true)
        pending = nil
        pump(0.08)
        check(capture.phase == .idle && requests == [.audio], "late permission cannot open a camera")
        requests.removeAll()
    }
}

// A real iPhone removal can also post a generic runtime error and return an
// NSError with AVErrorRecordingSuccessfullyFinishedKey set on the saved file.
func testReconnect(studio: Studio, folder: URL) throws {
    let capture = studio.capture
    var previousOutput: TestMovie?
    var previousURL: URL?
    for outcome in ["phone", "reconnected", "missing", "empty", "failed", "microphone", "camera"] {
        let session = RecordingSession()
        let movie = TestMovie()
        capture.attach(session: session, devices: [], camera: nil, mode: .standard, output: movie, preview: nil)
        let oldFile = capture.lastFile
        capture.record(folder: folder, hook: "reconnect")
        check(movie.requested.wait(timeout: .now() + 1) == .success, "new output starts")
        let url = movie.file!
        check(oldFile != url, "new take has a separate path")
        capture.fileOutput(movie, didStartRecordingTo: url, from: [])
        pump(0.04)
        if let previousOutput, let previousURL {
            capture.fileOutput(previousOutput, didFinishRecordingTo: previousURL, from: [], error: nil)
            pump(0.04)
            check(capture.phase == .recording && capture.lastFile == oldFile, "ignore old output after reconnect")
        }
        var error: Error?
        if outcome == "reconnected" {
            check(capture.issue.isEmpty, "new recording starts with a clean status")
            capture.stop()
        } else {
            let reason: Capture.Interruption = outcome == "camera" ? .camera : outcome == "microphone" ? .microphone : .phone
            capture.interrupt(reason)
            NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
            pump(0.04)
            check(capture.issue == reason.rawValue + " Finishing your recording…", "do not promise a save before file completion")
            error = NSError(domain: AVFoundationErrorDomain, code: -11847, userInfo: [
                AVErrorRecordingSuccessfullyFinishedKey: outcome != "failed",
                NSLocalizedDescriptionKey: "Recording Stopped"
            ])
        }
        check(movie.stopped.wait(timeout: .now() + 1) == .success, "one stop on current output")
        if outcome != "missing" { try Data((outcome == "empty" ? "" : outcome).utf8).write(to: url) }
        capture.fileOutput(movie, didFinishRecordingTo: url, from: [], error: error)
        let deadline = Date().addingTimeInterval(2)
        while capture.phase != (outcome == "reconnected" ? .ready : .idle) && Date() < deadline { pump(0.02) }
        if ["failed", "missing", "empty"].contains(outcome) {
            check(capture.issue.contains("couldn’t be saved") && !capture.issue.contains("has been saved"), "no false save confirmation")
            check(capture.lastFile == oldFile, "failed take leaves previous file untouched")
        } else {
            let expected = ["phone":"iPhone", "camera":"Camera", "microphone":"Microphone"][outcome]
            check(capture.issue == (expected.map { $0 + " disconnected. Your recording has been saved." } ?? ""), "device-specific confirmation")
            check(capture.lastFile == url, "points to current take")
            if outcome == "reconnected" {
                check(try String(contentsOf: previousURL!, encoding:.utf8) == "phone", "first take survives second recording")
            }
        }
        capture.disconnect()
        pump(0.08)
        check(capture.phase == .idle && capture.canEditInputs, "ready for next camera session")
        previousOutput = movie
        previousURL = url
        capture.issue = ""
    }
}
