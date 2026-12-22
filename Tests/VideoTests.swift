import AVFoundation
import AppKit

func testCameraOptions(defaults: UserDefaults, capture: Capture) {
    let interval = CMTime(value: 1, timescale: 30)
    let half = CMTime(value: 1, timescale: 2)
    check(VideoMode.rates(minimum: interval, maximum: half) == [24,25,30], "no 60 fps on a 30 fps format")
    let fractional = CMTime(value: 1001, timescale: 30000)
    check(VideoMode.rates(minimum: fractional, maximum: fractional) == [29.97], "fractional frame rate")
    check(VideoMode.rates(minimum: .invalid, maximum: half).isEmpty, "ignore an invalid range")
    let wide = VideoMode(size: FrameSize(1920, 1440), fps: 60)
    let hd = VideoMode(size: FrameSize(1280, 720), fps: 30)
    let modes: [VideoMode] = [wide, .standard, hd]
    check(VideoMode.best(modes) == .standard, "default to 1080p at 30 fps")
    check(VideoMode.best(modes, near: wide) == wide, "prefer a saved camera mode")
    check(VideoMode.best([hd], near: wide) == hd, "fall back from an unavailable mode")
    check(VideoMode.best([]) == nil, "no invented camera formats")
    check(CameraSettings(mode: wide, zoom: 0.5).resolved(for: modes).zoom == 1, "no fake ultra-wide crop")
    check(CameraSettings(mode: wide, zoom: 9).resolved(for: modes).zoom == 3, "clamp excessive zoom")
    for (index, camera) in capture.cameras.enumerated() {
        check(Set(camera.modes).count == camera.modes.count, "merge duplicate frame rates")
        guard let mode = camera.modes.last else { continue }
        capture.setMode(mode, for: camera)
        capture.setZoom(index == 0 ? 1.35 : 2, for: camera)
        let reopened = Capture(defaults: defaults)
        check(reopened.settings(for: camera).mode == mode, "camera mode restored")
        check(reopened.settings(for: camera).zoom == (index == 0 ? 1.35 : 2), "zoom restored per camera")
        check(reopened.session == nil, "preparing framing never activates an input")
    }
    let size = CGSize(width: 1920, height: 1080)
    check(FrameSize(1920, 1080).detail(at: 2) == "960 × 540", "effective resolution")
    let centre = CGRect(x: 480, y: 270, width: 960, height: 540)
    check(centre.applying(Framing.transform(size: size, zoom: 2)) == CGRect(origin: .zero, size: size), "2× centred crop")
    let surface = CameraSurface(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
    let preview = AVCaptureVideoPreviewLayer()
    surface.show(preview)
    surface.imageSize = size
    surface.zoom = 2
    surface.layout()
    check(preview.superlayer?.frame == CGRect(x: 0, y: 87.5, width: 400, height: 225), "fit aperture to stage")
    check(preview.frame == CGRect(x: -200, y: -112.5, width: 800, height: 450), "preview zoom inside aperture")
    let second = CameraSurface(frame: surface.bounds)
    second.show(preview)
    surface.detach()
    check(preview.superlayer != nil && second.preview === preview, "late teardown preserves the new preview")
    second.detach()
    check(preview.superlayer == nil, "detached preview leaves no layer behind")
}

// A white centre on black makes an incorrect crop immediately detectable, without a real input.
func testZoomMovie() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("take.mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180
    ])
    writer.add(video)
    check(writer.startWriting(), "start movie fixture")
    writer.startSession(atSourceTime: .zero)
    var buffer: CVPixelBuffer?
    check(CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer) == kCVReturnSuccess, "video buffer")
    let pixelBuffer = buffer!
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    let data = CVPixelBufferGetBaseAddress(pixelBuffer)!
    for y in 0..<180 {
        let row = data.advanced(by: y * CVPixelBufferGetBytesPerRow(pixelBuffer)).assumingMemoryBound(to: UInt32.self)
        for x in 0..<320 {
            row[x] = (80..<240).contains(x) && (45..<135).contains(y) ? 0xffffffff : 0xff000000
        }
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
    let limit = Date().addingTimeInterval(10)
    for frame in 0..<30 {
        while !video.isReadyForMoreMediaData && Date() < limit { try await Task.sleep(nanoseconds: 5_000_000) }
        check(video.isReadyForMoreMediaData && adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 60)), "append fixture")
    }
    writer.endSession(atSourceTime: CMTime(value: 1, timescale: 2))
    video.markAsFinished()
    await writer.finishWriting()
    check(writer.status == .completed, "write movie fixture")
    let original = try Data(contentsOf: url)
    let destination = dir.appendingPathComponent("zoomed.mov")
    check(try await Framing.render(url, zoom: 1, destination: destination) == url, "skip 1× export")
    check(try Data(contentsOf: url) == original, "1× keeps original bytes")
    func corner(_ url: URL) async throws -> Double {
        let frame = try await AVAssetImageGenerator(asset: AVURLAsset(url: url)).image(at: .zero).image
        return NSBitmapImageRep(cgImage: frame).colorAt(x: 20, y: 20)!.usingColorSpace(.deviceRGB)!.redComponent
    }
    check(try await corner(url) < 0.1, "black border in full frame")
    check(try await Framing.render(url, zoom: 2, destination: destination) == destination, "export path")
    check(try Data(contentsOf: url) == original, "successful export preserves full original")
    check(try await corner(destination) > 0.9, "saved crop removes black border")
    let asset = AVURLAsset(url: destination)
    let track = try await asset.loadTracks(withMediaType: .video).first!
    check(try await track.load(.naturalSize) == CGSize(width: 320, height: 180), "resolution unchanged")
    check(abs(try await track.load(.nominalFrameRate) - 60) < 0.1, "60 fps preserved")
    let broken = dir.appendingPathComponent("broken.mov")
    let bytes = Data("invalid file".utf8)
    try bytes.write(to: broken)
    do { _ = try await Framing.render(broken, zoom: 2, destination: destination); check(false, "reject invalid input") }
    catch { check(try Data(contentsOf: broken) == bytes, "failed export leaves full take untouched") }
    check(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 3, "no temporary exports remain")
}
