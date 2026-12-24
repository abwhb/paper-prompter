import AVFoundation
import Foundation

/// One decode per recording, using only the model in this app's resources.
final class LocalSpeech: @unchecked Sendable {
    static let limit = 180
    static let languages = ["auto", "en", "ur", "tr", "hi", "ar", "es", "fr", "de", "it", "pt", "zh", "ja"]
    static func displayName(_ code: String) -> String {
        guard code != "auto" else { return "Auto" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private let lock = NSLock()
    private var stopped = false
    var cancelled: Bool { lock.withLock { stopped } }
    func cancel() { lock.withLock { stopped = true } }

    // AVAudioRecorder writes compact AAC. Convert in small blocks, including the resampler's tail.
    private func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard file.length > 0, source.sampleRate > 0,
            Double(file.length) / source.sampleRate <= Double(Self.limit + 1),
            let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
            let converter = AVAudioConverter(from: source, to: target),
            let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 4096),
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 4096)
        else { throw PaperError("Check the recording length and format.") }
        var samples = [Float]()
        let maxSamples = (Self.limit + 1) * 16_000
        samples.reserveCapacity(min(maxSamples, Int(Double(file.length) * 16_000 / source.sampleRate)))
        var readFailed = false
        while !cancelled {
            var error: NSError?
            let result = converter.convert(to: output, error: &error) { packets, state in
                do {
                    // Some AAC decoders report an error if asked for a buffer after the final frame.
                    let remaining = file.length - file.framePosition
                    guard remaining > 0 else {
                        state.pointee = .endOfStream
                        return nil
                    }
                    let frames = min(AVAudioFrameCount(remaining), input.frameCapacity, packets)
                    try file.read(into: input, frameCount: frames)
                    if input.frameLength > 0 {
                        state.pointee = .haveData
                        return input
                    }
                } catch { readFailed = true }
                state.pointee = .endOfStream
                return nil
            }
            guard !readFailed, result != .error, let channel = output.floatChannelData?[0],
                samples.count + Int(output.frameLength) <= maxSamples
            else { throw PaperError("Couldn’t decode this recording.") }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            if result == .endOfStream || output.frameLength == 0 { break }
        }
        guard !cancelled else { throw CancellationError() }
        // Keep silence and stray taps out of the language detector.
        var voiced = 0
        for start in stride(from: 0, to: samples.count, by: 320) {
            let end = min(start + 320, samples.count)
            let power = samples[start..<end].reduce(Float(0)) { $0 + $1 * $1 }
            if power > Float(end - start) * 0.000004 { voiced += 1 }
        }
        guard samples.count >= 6400, voiced >= 8 else { throw PaperError("No clear speech detected.") }
        return samples
    }

    func transcribe(_ url: URL, language: String) throws -> String {
        let audio = try samples(url)
        guard let model = Bundle.main.url(forResource: "ggml-base-q5_1", withExtension: "bin") else {
            throw PaperError("The offline voice model is missing.")
        }
        var config = whisper_context_default_params()
        config.use_gpu = false
        guard let context = model.path.withCString({ whisper_init_from_file_with_params($0, config) }) else {
            throw PaperError("Couldn’t load the offline voice model.")
        }
        defer { whisper_free(context) }
        guard !cancelled else { throw CancellationError() }
        var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        p.n_threads = Int32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 1)))
        p.print_realtime = false
        p.print_special = false
        p.print_progress = false
        p.print_timestamps = false
        p.translate = false
        p.no_context = true
        p.suppress_nst = true
        p.greedy.best_of = 1
        p.abort_callback_user_data = Unmanaged.passUnretained(self).toOpaque()
        p.abort_callback = { ptr in
            guard let ptr else { return false }
            return Unmanaged<LocalSpeech>.fromOpaque(ptr).takeUnretainedValue().cancelled
        }
        let code = Self.languages.contains(language) ? language : "auto"
        let result = code.withCString { lang in
            p.language = lang
            return audio.withUnsafeBufferPointer { buf in
                whisper_full(context, p, buf.baseAddress, Int32(buf.count))
            }
        }
        guard !cancelled else { throw CancellationError() }
        guard result == 0 else { throw PaperError("Offline transcription failed.") }
        let text = (0..<whisper_full_n_segments(context)).compactMap { i -> String? in
            guard let bytes = whisper_full_get_segment_text(context, i),
                whisper_full_get_segment_no_speech_prob(context, i) < 0.85 else { return nil }
            return String(cString: bytes).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }.joined(separator: " ")
        guard !text.isEmpty else { throw PaperError("No clear speech detected.") }
        return text
    }
}
