import AVFoundation
import SwiftUI

final class Lens: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?
    func attach(_ session: AVCaptureSession) {
        preview.session = session
        guard let device = session.inputs.compactMap({ ($0 as? AVCaptureDeviceInput)?.device })
            .first(where: { $0.hasMediaType(.video) }) else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        rotation = coordinator
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            DispatchQueue.main.async {
                if let connection = self?.preview.connection, connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
            }
        }
    }
}
struct CameraView: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> Lens {
        let v = Lens()
        v.preview.videoGravity = .resizeAspectFill
        v.attach(session)
        return v
    }
    func updateUIView(_ v: Lens, context: Context) { if v.preview.session !== session { v.attach(session) } }
}

struct StudioView: View {
    let script: String
    let folder: URL
    let onSave: (String) -> Void
    @StateObject private var camera = Camera()
    @State private var choices = Choices()
    @State private var playing = false
    @State private var settings = false
    @State private var offset = 0.0
    @State private var baseline: Double?
    @State private var previous = Date()
    @State private var contentHeight = 1.0
    @State private var started: Date?
    @AppStorage("videoQuality") var quality = "1080p"
    @AppStorage("wpm") var wpm = 140.0
    @AppStorage("textSize") var size = 34.0
    @AppStorage("mirror") var mirror = false
    @AppStorage("direction") var directions = true
    @AppStorage("eye") var eye = 0.25
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var life
    private let clock = Timer.publish(every: 1 / 30.0, on: .main, in: .common).autoconnect()
    private var document: Script { Script(script) }
    @State private var display = Text("")
    @State private var words = 1.0
    func reset() {
        offset = 0
        playing = false
        words = 0
        var all = AttributedString()
        for line in document.selected(choices, directions: directions) {
            for token in line.tokens {
                var text = AttributedString(token.text + " ")
                text.foregroundColor =
                    token.style == .accent ? Color.golden : token.style == .speech ? .white : .orange
                all += text
                words += token.weight
            }
            all += AttributedString("\n")
        }
        display = Text(all)
        words = max(words, 1)
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session = camera.session {
                CameraView(session: session).ignoresSafeArea()
                Color.black.opacity(0.47).ignoresSafeArea()
            }
            VStack(spacing: 10) {
                HStack {
                    Button("Done") {
                        camera.close()
                        dismiss()
                    }.disabled(camera.locked)
                    Spacer()
                    if let started {
                        Image(systemName: "record.circle.fill").foregroundStyle(Color.hot)
                        Text(started, style: .timer).monospacedDigit().frame(width: 80)
                    } else {
                        Text(
                            camera.phase == .off
                                ? "Rehearse"
                                : camera.phase == .ready
                                    ? camera.quality + " ready"
                                    : camera.phase == .finishing ? "Saving…" : "Connecting…"
                        ).font(.subheadline.bold())
                    }
                    Spacer()
                    Button {
                        playing = false
                        settings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                    }.accessibilityLabel("Reader settings").disabled(camera.locked)
                }
                GeometryReader { g in
                    ZStack(alignment: .top) {
                        display.font(.system(size: size, weight: .bold, design: .rounded)).multilineTextAlignment(
                            .center
                        )
                        .lineSpacing(size * 0.24).frame(width: max(1, min(685, g.size.width - 24))).fixedSize(
                            horizontal: false, vertical: true
                        )
                        .background(
                            GeometryReader { m in
                                Color.clear.onAppear { contentHeight = m.size.height }.onChange(of: m.size.height) {
                                    _, h in
                                    // Preserve progress when lines wrap after a fold or rotation.
                                    if contentHeight > 1, h > 1 {
                                        offset = min(h, offset * h / contentHeight)
                                        baseline = nil
                                    }
                                    if h > 1 { contentHeight = h }
                                }
                            }
                        )
                        .scaleEffect(x: mirror ? -1 : 1, y: 1)
                        .offset(y: g.size.height * eye - offset)
                        HStack {
                            Image(systemName: "arrowtriangle.right.fill")
                            Spacer()
                            Image(systemName: "arrowtriangle.left.fill")
                        }.accessibilityHidden(true).font(.caption).foregroundStyle(Color.golden).offset(y: g.size.height * eye + size / 2)
                    }.frame(width: g.size.width, height: g.size.height, alignment: .top).clipped().contentShape(
                        Rectangle()
                    )
                    .gesture(
                        DragGesture().onChanged { v in
                            playing = false
                            if baseline == nil { baseline = offset }
                            offset = max(0, min(contentHeight, (baseline ?? 0) - v.translation.height))
                        }.onEnded { _ in baseline = nil })
                    .accessibilityAction(named: "Previous passage") {
                        playing = false
                        offset = max(0, offset - g.size.height * 0.5)
                    }
                    .accessibilityAction(named: "Next passage") {
                        playing = false
                        offset = min(contentHeight, offset + g.size.height * 0.5)
                    }
                }
                if !camera.status.isEmpty {
                    Text(camera.status).font(.caption.bold()).multilineTextAlignment(.center)
                }
                if camera.phase == .ready {
                    HStack {
                        ForEach(camera.zoomOptions, id: \.self) { n in
                            Button(String(format: "%g×", n)) { camera.setZoom(n) }.foregroundStyle(
                                abs(camera.zoom - n) < 0.01 ? Color.golden : Color.white
                            ).frame(width: 44, height: 44)
                            .accessibilityLabel("Zoom \(n.formatted()) times")
                            .accessibilityAddTraits(abs(camera.zoom - n) < 0.01 ? .isSelected : [])
                        }
                    }
                }
                HStack {
                    Button {
                        offset = 0
                        playing = false
                    } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                    }.accessibilityLabel("Reset")
                    Slider(value: $wpm, in: 60...240, step: 5).tint(.golden)
                        .accessibilityLabel("Reading speed")
                        .accessibilityValue("\(Int(wpm)) words per minute")
                    Text("\(Int(wpm)) wpm").font(.caption.monospacedDigit().bold()).accessibilityHidden(true)
                }
                HStack(spacing: 14) {
                    if camera.phase == .off {
                        Button {
                            camera.front.toggle()
                        } label: {
                            Image(systemName: "camera.rotate")
                            Text(camera.front ? "Front" : "Rear").font(.caption)
                        }
                        Button {
                            camera.open(preferred: quality)
                        } label: {
                            Label("Camera", systemImage: "video")
                        }.font(.subheadline.bold())
                    } else if camera.phase == .ready || camera.locked {
                        Button {
                            if camera.locked { camera.stop() } else { camera.record(folder) }
                        } label: {
                            Label(
                                camera.locked ? "Stop" : "Record",
                                systemImage: camera.locked ? "stop.fill" : "record.circle"
                            ).font(.headline)
                                .padding(15).background(Color.redInk, in: Capsule())
                        }.disabled(camera.phase == .finishing)
                        if camera.phase == .ready {
                            Button {
                                camera.close()
                            } label: {
                                Image(systemName: "video.slash").frame(width: 44, height: 44)
                            }.accessibilityLabel("Turn off camera")
                        }
                    }
                    Spacer()
                    Button {
                        if offset >= contentHeight { offset = 0 }
                        playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 60, height: 60)
                            .foregroundStyle(Color.ink).background(Color.golden, in: Circle())
                    }.accessibilityLabel(playing ? "Pause" : "Play")
                }
            }.padding(.horizontal, 16).frame(maxWidth: 740)
        }.foregroundStyle(.white).tint(.white).preferredColorScheme(.dark).interactiveDismissDisabled()
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                reset()
                camera.onSave = onSave
                camera.onStart = {
                    started = Date()
                    offset = 0
                    playing = true
                }
                camera.onStop = {
                    started = nil
                    playing = false
                }
            }.onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                camera.close()
                camera.onStart = {}
                camera.onStop = {}
                camera.onSave = { _ in }
            }
            .onChange(of: life) { _, state in
                if state == .background {
                    playing = false
                    camera.close()
                }
            }
            .onReceive(clock) { now in
                let elapsed = max(0, min(0.15, now.timeIntervalSince(previous)))
                previous = now
                if playing {
                    offset += elapsed * wpm * contentHeight / (60 * words)
                    if offset >= contentHeight { playing = false }
                }
            }
            .sheet(isPresented: $settings) {
                NavigationStack {
                    Form {
                        Section {
                            Picker("Video quality", selection: $quality) {
                                ForEach(Camera.presets, id: \.0) { preset in Text(preset.0).tag(preset.0) }
                            }.disabled(camera.phase != .off)
                        } footer: {
                            Text(
                                camera.phase == .off
                                    ? "Choose a quality before turning on the camera. You’ll see the available zoom levels in the preview."
                                    : "Turn off the camera to change the recording quality.")
                        }
                        Section("Text size") {
                            Slider(value: $size, in: 22...64, step: 2)
                            Text("Your next line").font(.system(size: size, weight: .bold))
                        }
                        Section("Eye line") { Slider(value: $eye, in: 0.05...0.65) }
                        Toggle("Mirror text", isOn: $mirror)
                        Toggle("Show delivery cues", isOn: $directions)
                        if document.hooks.count > 1 {
                            Picker("Opening", selection: $choices.hook) {
                                ForEach(Array(document.hooks.enumerated()), id: \.offset) { i, h in
                                    Text(h.title).tag(i)
                                }
                            }
                        }
                        if document.endings.count > 1 {
                            Picker("Ending", selection: $choices.ending) {
                                ForEach(Array(document.endings.enumerated()), id: \.offset) { i, e in
                                    Text(e.title).tag(i)
                                }
                            }
                        }
                    }.navigationTitle("Reader").toolbar { Button("Done") { settings = false } }
                }.presentationDetents([.medium, .large]).tint(.golden)
            }.onChange(of: choices) { _, _ in reset() }.onChange(of: directions) { _, _ in reset() }
    }
}
