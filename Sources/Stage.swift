import SwiftUI
import AVFoundation

final class Transport: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var count = 0
    @Published private(set) var remaining = 0
    @Published private(set) var section = ""
    @Published private(set) var words = 0
    @Published private(set) var progress = 0.0
    weak var stage: PaperStage?
    private var timer: Timer?
    private var startTime: Double = 0
    private var last: Double = 0
    var position = 0.0

    func reset() { pause(); move(to: 0) }
    func pause() {
        timer?.invalidate()
        timer = nil
        if running { running = false }
        if count != 0 { count = 0 }
    }
    func toggle() {
        if running || count > 0 { pause(); return }
        if position >= (stage?.script.total ?? 0) { position = 0 }
        start(countdown: position == 0 && stage?.options.countdown == true)
    }
    func start(countdown: Bool) {
        guard let stage, stage.script.total > 0 else { return }
        pause()
        startTime = ProcessInfo.processInfo.systemUptime + (countdown ? 3 : 0)
        last = startTime
        count = countdown ? 3 : 0
        running = !countdown
        let t = Timer(timeInterval: 1/60, repeats: true) { [weak self] timer in
            guard let self, let stage = self.stage else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            if now < self.startTime {
                let left = Int(ceil(self.startTime - now))
                if self.count != left { self.count = left }
                return
            }
            if self.count > 0 { self.count = 0; self.running = true }
            self.move(to: self.position + min(now - self.last, 0.15) * stage.options.speed / 60)
            self.last = now
            if self.position >= stage.script.total { self.pause() }
        }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }
    func move(to value: Double) {
        guard let stage else { return }
        let layout = stage.script
        position = min(max(0, value), layout.total)
        stage.needsDisplay = true
        let left = Int(ceil((layout.total - position) * 60 / stage.options.speed))
        let label = layout.rows.isEmpty ? "No script" : layout.rows[layout.index(at: position)].section
        if remaining != left { remaining = left }
        if section != label { section = label }
        if words != layout.words { words = layout.words }
        let fraction = layout.total > 0 ? position / layout.total : 0
        if abs(progress - fraction) > 0.005 || (progress != fraction && (fraction == 0 || fraction == 1)) { progress = fraction }
    }
    func nudge(_ steps: Int) {
        guard let script = stage?.script, !script.rows.isEmpty else { return }
        let i = min(script.rows.count - 1, max(0, script.index(at: position) + steps))
        move(to: script.rows[i].start)
    }
}

final class PaperStage: NSView {
    override var isFlipped: Bool { true }
    var options = ReaderOptions()
    var paragraphs = [Script.Paragraph]()
    var script = Layout([], width: 0, options: ReaderOptions())
    weak var transport: Transport?
    var column: CGFloat { max(80, (bounds.width - 50) * options.column / 100) }
    private var lastWidth: CGFloat = -1
    override func layout() { super.layout(); if column != lastWidth { reflow() } }
    func reflow() {
        lastWidth = column
        script = Layout(paragraphs, width: column, options: options)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("Prompter")
        setAccessibilityValue(paragraphs.map { $0.tokens.map(\.text).joined(separator: " ") }.joined(separator: "\n"))
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in
            guard let control = self?.transport else { return }
            control.move(to: control.position)
        }
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(nil) }
    override func mouseDragged(with event: NSEvent) { scroll(-event.deltaY) }
    override func scrollWheel(with event: NSEvent) { scroll(-event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 14)) }
    private func scroll(_ delta: CGFloat) {
        guard let control = transport, !script.rows.isEmpty else { return }
        let row = script.rows[script.index(at: control.position)]
        control.move(to: control.position + delta / (options.size * options.spacing) * row.duration)
    }

    override func draw(_ dirtyRect: NSRect) {
        let yellow = NSColor(srgbRed: 1, green: 0.85, blue: 0.29, alpha: 1)
        let height = options.size * options.spacing
        let guide = max(0.7 * height, bounds.height * options.eye / 100)
        guard let control = transport, !script.rows.isEmpty else {
            let label = "Write or open a script"
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor.white]
            label.draw(at: CGPoint(x: bounds.midX - label.size(withAttributes: attrs).width/2, y: bounds.midY - 16), withAttributes: attrs)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if options.mirror {
            let t = NSAffineTransform()
            t.translateX(by: bounds.width, yBy: 0)
            t.scaleX(by: -1, yBy: 1)
            t.concat()
        }
        yellow.setFill()
        let triangle = NSBezierPath()
        triangle.move(to: CGPoint(x: 11, y: guide - 7))
        triangle.line(to: CGPoint(x: 20, y: guide))
        triangle.line(to: CGPoint(x: 11, y: guide + 7))
        triangle.close()
        triangle.fill()
        let index = script.index(at: control.position)
        let line = script.rows[index]
        let fraction = index == script.rows.count - 1 ? 0 : (control.position - line.start) / line.duration
        let offset = Double(index) + fraction
        let span = Int(bounds.height / height) + 2
        for i in max(0, index-span)...min(script.rows.count-1, index+span) {
            let row = script.rows[i]
            let y = guide + (Double(i) - offset) * height
            if y < -height || y > bounds.height + height { continue }
            let active = abs(Double(i) - offset) <= 0.5
            let opacity = active ? 1.0 : (y < guide ? 0.32 : max(0.22, 0.88 - (y-guide)/bounds.height))
            let scale = min(1, column / max(1, row.width))
            var x = bounds.midX - row.width * scale / 2
            for run in row.runs {
                let face = Layout.face(run, script.font)
                let font = NSFont(descriptor: face.fontDescriptor, size: face.pointSize * scale) ?? face
                let color: NSColor = run.style == .direction ? .systemMint :
                    (run.style == .accent || run.style == .beat ? yellow : .white)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.withAlphaComponent(opacity)]
                let size = run.text.size(withAttributes: attrs)
                run.text.draw(at: CGPoint(x: x, y: y - size.height / 2), withAttributes: attrs)
                x += size.width + script.gap * scale
            }
        }
    }
}

struct Stage: NSViewRepresentable {
    let control: Transport
    let options: ReaderOptions
    let paragraphs: [Script.Paragraph]
    func makeNSView(context: Context) -> PaperStage {
        let view = PaperStage()
        view.transport = control
        control.stage = view
        return view
    }
    func updateNSView(_ view: PaperStage, context: Context) {
        guard view.paragraphs != paragraphs || view.options != options else { return }
        view.paragraphs = paragraphs
        view.options = options
        view.reflow()
    }
}

final class CameraSurface: NSView {
    private(set) weak var preview: AVCaptureVideoPreviewLayer?
    private let aperture = CALayer()
    var imageSize = CGSize(width: 16, height: 9)
    var zoom = 1.0
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        aperture.masksToBounds = true
        layer?.addSublayer(aperture)
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ layer: AVCaptureVideoPreviewLayer) {
        guard preview !== layer || layer.superlayer !== aperture else { return }
        detach()
        preview = layer
        layer.videoGravity = .resizeAspect
        aperture.addSublayer(layer)
        needsLayout = true
    }
    func detach() {
        // The layer may already have moved from the sidebar to the reading stage.
        if preview?.superlayer === aperture { preview?.removeFromSuperlayer() }
        preview = nil
    }
    override func layout() {
        super.layout()
        guard let preview, preview.superlayer === aperture,
              !bounds.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        aperture.frame = AVMakeRect(aspectRatio: imageSize, insideRect: bounds)
        preview.frame = aperture.bounds.applying(Framing.transform(size: aperture.bounds.size, zoom: zoom))
        CATransaction.commit()
    }
}
struct Preview: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    let mode: VideoMode?
    let zoom: Double
    func makeNSView(context: Context) -> CameraSurface { CameraSurface(frame: .zero) }
    func updateNSView(_ view: CameraSurface, context: Context) {
        view.show(layer)
        let size = (mode ?? .standard).size.dimensions
        if view.imageSize != size || view.zoom != zoom {
            view.imageSize = size
            view.zoom = zoom
            view.needsLayout = true
        }
    }
    static func dismantleNSView(_ view: CameraSurface, coordinator: ()) { view.detach() }
}
