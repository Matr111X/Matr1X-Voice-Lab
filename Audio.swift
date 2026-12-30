import Foundation
import AVFoundation

private let maxSamples = 120 * 16_000

struct Segmenter {
    private var data = [Float]()
    private var begin = 0, scan = 0, quiet = 0, spoken = 0
    private var peak = 0.0
    private var overlap = false
    private var finished = false

    mutating func feed(_ samples: [Float], final: Bool) -> [([Float], Bool)] {
        guard !finished else { return [] }
        data.append(contentsOf: samples.prefix(maxSamples - data.count))
        var result = [([Float], Bool)]()
        let frame = 320 // 20 ms
        while scan + frame <= data.count {
            let energy = data[scan..<(scan + frame)].reduce(0.0) { $0 + Double($1) * Double($1) }
            scan += frame
            let rms = sqrt(energy / Double(frame))
            peak = max(peak, rms)
            if rms < max(0.0015, peak * 0.055) {
                quiet += 1
            } else {
                quiet = 0
                spoken += 1
            }
            let length = scan - begin
            guard spoken >= 12, length >= 64_000, quiet >= 18 || length >= 144_000 else { continue }
            result.append((Array(data[begin..<scan]), overlap))
            // Keep context on forced cuts without scanning those frames twice.
            overlap = quiet < 5
            begin = overlap ? scan - 10_400 : scan
            peak = 0
            quiet = 0
            spoken = 0
        }
        if final {
            finished = true
            let tail = data[scan...].contains { abs(Double($0)) > 0.003 }
            if begin < data.count && (begin == 0 || peak > 0.0015 || tail) {
                result.append((Array(data[begin...]), overlap))
            }
            data.removeAll()
        }
        return result
    }
}

final class LabAudio {
    private var engine: AVAudioEngine?
    private var generation = 0
    private var capture: Capture?

    static func prewarm() {
        DispatchQueue.global(qos:.utility).async {
            let engine = AVAudioEngine()
            _ = engine.inputNode.outputFormat(forBus: 0)
            try? engine.start()
            engine.stop()
        }
    }

    func start(onSamples: @escaping ([Float]) -> Void, onError: @escaping (String) -> Void) {
        precondition(Thread.isMainThread)
        stop()
        let token = generation
        let authorized = { [weak self] (allowed: Bool) in
            guard let self, self.generation == token else { return }
            guard allowed else {
                onError("请在系统设置 → 隐私与安全性 → 麦克风中允许录音。")
                return
            }
            do {
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0,
                      format.commonFormat == .pcmFormatFloat32 else { throw AudioFailure.unavailable }
                let capture = try Capture(rate: format.sampleRate, samples: onSamples, error: onError)
                self.engine = engine
                self.capture = capture
                node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak capture] buffer, _ in
                    capture?.receive(buffer)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == token else { return }
                        self.deliver()
                    }
                }
                try engine.start()
            } catch {
                self.stop()
                onError(error.localizedDescription)
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: authorized(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { authorized(granted) }
            }
        default: authorized(false)
        }
    }

    private func deliver() {
        guard let capture else { return }
        let (chunk, failure) = capture.take(final: false)
        if let failure {
            stop()
            capture.error(failure.localizedDescription)
        } else {
            if capture.remaining == 0 { stop() }
            if !chunk.isEmpty { capture.samples(chunk) }
        }
    }

    func stop() {
        precondition(Thread.isMainThread)
        generation &+= 1 // Invalidate queued callbacks, including an outstanding permission request.
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        guard let capture else { return }
        self.capture = nil
        let (chunk, failure) = capture.take(final: true)
        if !chunk.isEmpty { capture.samples(chunk) }
        if let failure { capture.error(failure.localizedDescription) }
    }

    // Drain queued audio synchronously on stop, before the caller finalizes segmentation.
    private final class Capture {
        let samples: ([Float]) -> Void
        let error: (String) -> Void
        private let resampler: Resampler
        private let lock = NSLock()
        private var pending = [Float]()
        private var failure: Error?
        private(set) var remaining = maxSamples

        init(rate: Double, samples: @escaping ([Float]) -> Void, error: @escaping (String) -> Void) throws {
            resampler = try Resampler(rate: rate)
            self.samples = samples
            self.error = error
        }

        func receive(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            do { pending += try resampler.convert(buffer) }
            catch { failure = error }
        }

        func take(final: Bool) -> ([Float], Error?) {
            lock.lock()
            defer { lock.unlock() }
            if final {
                do { pending += try resampler.convert(nil) }
                catch { failure = error }
            }
            let chunk = Array(pending.prefix(remaining))
            remaining -= chunk.count
            defer { pending = []; failure = nil }
            return (chunk, failure)
        }
    }

    static func wav(_ samples: [Float]) -> Data {
        let pcm = samples.prefix(maxSamples).map { sample -> Int16 in
            guard sample.isFinite else { return 0 }
            return Int16(floor(max(-32768, min(32767, Double(sample) * 32768)) + 0.5)).littleEndian
        }
        let size = UInt32(pcm.count * 2)
        var data = Data(capacity: 44 + Int(size))
        func put(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        put(36 + size)
        data.append(contentsOf: "WAVEfmt ".utf8)
        put(16)
        put(0x00010001) // PCM, mono
        put(16_000)
        put(32_000)
        put(0x00100002) // block alignment, bits per sample
        data.append(contentsOf: "data".utf8)
        put(size)
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}

private enum AudioFailure: LocalizedError {
    case invalid, tooLong, unavailable
    var errorDescription: String? {
        switch self {
        case .invalid: return "无法读取或转换音频。"
        case .tooLong: return "音频不能超过 120 秒。"
        case .unavailable: return "没有可用的麦克风。"
        }
    }
}

// A single converter per stream keeps fractional sample positions across buffers.
private final class Resampler {
    private let mono: AVAudioFormat
    private let converter: AVAudioConverter?
    private let output: AVAudioPCMBuffer

    init(rate: Double) throws {
        guard rate > 0, rate.isFinite,
              let input = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 4096) else {
            throw AudioFailure.invalid
        }
        mono = input
        output = buffer
        converter = AVAudioConverter(from: input, to: target)
        if rate != 16_000 && converter == nil { throw AudioFailure.invalid }
    }

    func convert(_ input: AVAudioPCMBuffer?) throws -> [Float] {
        var next: AVAudioPCMBuffer?
        if let input {
            let n = Int(input.frameLength), channels = Int(input.format.channelCount)
            guard n > 0 else { return [] }
            guard channels > 0, let src = input.floatChannelData,
                  let buffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: input.frameLength),
                  let dst = buffer.floatChannelData?[0] else { throw AudioFailure.invalid }
            buffer.frameLength = input.frameLength
            for i in 0..<n {
                var sum: Float = 0
                for c in 0..<channels { sum += src[c][i * input.stride] }
                dst[i] = sum / Float(channels)
            }
            if mono.sampleRate == 16_000 { return Array(UnsafeBufferPointer(start: dst, count: n)) }
            next = buffer
        }
        guard mono.sampleRate != 16_000, let converter else { return [] }
        var result = [Float]()
        while true {
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, state in
                if let chunk = next {
                    next = nil
                    state.pointee = .haveData
                    return chunk
                }
                state.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            if let error { throw error }
            guard status != .error else { throw AudioFailure.invalid }
            result.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
            if status != .haveData { return result }
        }
    }
}

extension LabAudio {
    static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let resampler = try Resampler(rate: format.sampleRate)
        guard Double(file.length) <= format.sampleRate * 120 else { throw AudioFailure.tooLong }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
            throw AudioFailure.invalid
        }
        var samples = [Float]()
        while file.framePosition < file.length {
            try file.read(into: buffer)
            if buffer.frameLength == 0 { break }
            samples += try resampler.convert(buffer)
            if samples.count > maxSamples { throw AudioFailure.tooLong }
        }
        samples += try resampler.convert(nil)
        guard !samples.isEmpty else { throw AudioFailure.invalid }
        guard samples.count <= maxSamples else { throw AudioFailure.tooLong }
        return samples
    }
}
