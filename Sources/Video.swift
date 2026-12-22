import AVFoundation

struct FrameSize: Codable, Hashable {
    let width: Int
    let height: Int

    init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    init(_ format: AVCaptureDevice.Format) {
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        self.init(Int(size.width), Int(size.height))
    }

    var dimensions: CGSize { CGSize(width: width, height: height) }
    func detail(at zoom: Double) -> String {
        "\(Int((Double(width) / zoom).rounded())) × \(Int((Double(height) / zoom).rounded()))"
    }
    var pixels: Int { width * height }
    var label: String {
        switch (width, height) {
        case (3840, 2160): return "4K UHD"
        case (1920, 1080): return "1080p HD"
        case (1280, 720): return "720p HD"
        default: return "\(width) × \(height)"
        }
    }
}

struct VideoMode: Codable, Hashable {
    let size: FrameSize
    // A label and preference key only. Use the camera's exact CMTime at fractional endpoints.
    let fps: Double
    var rateLabel: String { fps.rounded() == fps ? String(Int(fps)) : String(format: "%.2f", fps) }
    static let standard = VideoMode(size: FrameSize(1920, 1080), fps: 30)

    static func rates(minimum: CMTime, maximum: CMTime) -> [Double] {
        guard minimum.seconds > 0, maximum.seconds.isFinite, maximum >= minimum else { return [] }
        let fastest = 1 / minimum.seconds
        let slowest = 1 / maximum.seconds
        var rates = [24, 25, 30, 50, 60].filter {
            let interval = CMTime(value: 1, timescale: CMTimeScale($0))
            return minimum <= interval && interval <= maximum
        }.map(Double.init)
        if fastest <= 60.01 || rates.isEmpty {
            rates.append((fastest * 1000).rounded() / 1000)
        }
        if slowest >= 23 && slowest <= 60 {
            rates.append((slowest * 1000).rounded() / 1000)
        }
        return Set(rates).sorted()
    }

    static func modes(for device: AVCaptureDevice) -> [VideoMode] {
        var result = Set<VideoMode>()
        for format in device.formats {
            let size = FrameSize(format)
            guard size.width > 0, size.height > 0 else { continue }
            for range in format.videoSupportedFrameRateRanges {
                for rate in rates(minimum: range.minFrameDuration, maximum: range.maxFrameDuration) {
                    result.insert(VideoMode(size: size, fps: rate))
                }
            }
        }
        return result.sorted {
            if $0.size.pixels != $1.size.pixels { return $0.size.pixels > $1.size.pixels }
            if $0.size.width != $1.size.width { return $0.size.width > $1.size.width }
            return $0.fps < $1.fps
        }
    }

    static func best(_ modes: [VideoMode], near preference: VideoMode = .standard) -> VideoMode? {
        let target = modes.contains { $0.size == preference.size } ? preference : .standard
        let size = modes.contains { $0.size == target.size } ? target.size : modes.first?.size
        return modes.filter { $0.size == size }.min { abs($0.fps - target.fps) < abs($1.fps - target.fps) }
    }

    static func current(_ camera: AVCaptureDevice) -> VideoMode {
        let interval = camera.activeVideoMinFrameDuration.seconds
        let rate = interval.isFinite && interval > 0 ? (1000 / interval).rounded() / 1000 : 0
        return VideoMode(size: FrameSize(camera.activeFormat), fps: rate)
    }

    // macOS doesn't have the iOS inputPriority preset. Change format and rate together.
    func apply(to camera: AVCaptureDevice, session: AVCaptureSession) throws {
        let candidates = camera.formats.filter { FrameSize($0) == size }.sorted {
            ($0.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0) <
            ($1.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
        }
        for format in candidates {
            for range in format.videoSupportedFrameRateRanges {
                let lower = range.minFrameDuration, upper = range.maxFrameDuration
                guard Self.rates(minimum: lower, maximum: upper).contains(fps) else { continue }
                let duration: CMTime
                if (1000 / lower.seconds).rounded() / 1000 == fps { duration = lower }
                else if (1000 / upper.seconds).rounded() / 1000 == fps { duration = upper }
                else { duration = CMTime(value: 1, timescale: CMTimeScale(fps)) }
                guard duration >= lower, duration <= upper else { continue }
                session.beginConfiguration()
                defer { session.commitConfiguration() }
                try camera.lockForConfiguration()
                defer { camera.unlockForConfiguration() }
                camera.activeFormat = format
                camera.activeVideoMinFrameDuration = duration
                camera.activeVideoMaxFrameDuration = duration
                return
            }
        }
        throw CaptureIssue(message: "That format is unavailable. Refresh the camera and choose another quality.")
    }
}

struct CameraSettings: Codable, Equatable {
    var mode: VideoMode?
    var zoom = 1.0

    func resolved(for modes: [VideoMode]) -> CameraSettings {
        CameraSettings(mode: VideoMode.best(modes, near: mode ?? .standard), zoom: min(3, max(1, zoom)))
    }
}

// The recording and the two preview surfaces use exactly the same centred transform.
enum Framing {
    static func transform(size: CGSize, zoom: Double) -> CGAffineTransform {
        CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom,
                          tx: (1 - zoom) * size.width / 2, ty: (1 - zoom) * size.height / 2)
    }

    static let reserve: Int64 = 100 * 1024 * 1024

    static func checkSpace(in folder: URL, additional: Int64 = 0) throws {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available - reserve <= additional {
            throw CaptureIssue(message: "Free up disk space or choose another folder.")
        }
    }

    static func render(_ url: URL, zoom: Double, destination: URL) async throws -> URL {
        guard zoom > 1 else { return url }
        let folder = destination.deletingLastPathComponent()
        let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        try checkSpace(in: folder, additional: Int64(bytes))
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw CaptureIssue(message: "Couldn’t open this take for framing.")
        }
        let sourceSize = try await track.load(.naturalSize)
        let orientation = try await track.load(.preferredTransform)
        let rect = CGRect(origin: .zero, size: sourceSize).applying(orientation).standardized
        let duration = try await asset.load(.duration)
        let frame = try await track.load(.minFrameDuration)
        let composition = AVMutableVideoComposition()
        composition.renderSize = rect.size
        composition.frameDuration = frame.isNumeric && frame.seconds > 0 ? frame : CMTime(value: 1, timescale: 30)
        composition.sourceTrackIDForFrameTiming = track.trackID
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let normalized = orientation.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        layer.setTransform(normalized.concatenating(transform(size: rect.size, zoom: zoom)), at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        exporter.videoComposition = composition

        // Never replace the original. Only a complete export should appear in the Takes list.
        let output = folder.appendingPathComponent(".framing-\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: output) }
        exporter.outputURL = output
        exporter.outputFileType = .mov
        await exporter.export()
        guard exporter.status == .completed else {
            throw exporter.error ?? CaptureIssue(message: "The video export stopped.")
        }
        let result = AVURLAsset(url: output)
        guard let video = try await result.loadTracks(withMediaType: .video).first,
              try await video.load(.naturalSize) == rect.size,
              abs(try await result.load(.duration).seconds - duration.seconds) < 0.1,
              try await result.loadTracks(withMediaType: .audio).count == asset.loadTracks(withMediaType: .audio).count else {
            throw CaptureIssue(message: "The exported take failed validation.")
        }
        try FileManager.default.moveItem(at: output, to: destination)
        return destination
    }
}
