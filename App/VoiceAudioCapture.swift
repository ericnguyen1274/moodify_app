import AVFoundation
import Foundation

final class VoiceAudioCapture {
    private let sampleRate = 16_000.0
    private let captureDuration = 3.0

    func record() async throws -> [Float] {
        let session = AVAudioSession.sharedInstance()
        guard await hasMicrophonePermission() else {
            throw VoiceAudioCaptureError.permissionDenied
        }

        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        defer { try? session.setActive(false, options: .notifyOthersOnDeactivation) }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0,
              let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
              ),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else {
            throw VoiceAudioCaptureError.inputUnavailable
        }

        let samples = AudioSampleBuffer(limit: Int(sampleRate * captureDuration))
        input.installTap(onBus: 0, bufferSize: 1_024, format: inputFormat) { buffer, _ in
            let capacity = AVAudioFrameCount(
                ceil(Double(buffer.frameLength) * self.sampleRate / inputFormat.sampleRate) + 32
            )
            guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
                samples.markFailed()
                return
            }

            var suppliedInput = false
            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                guard !suppliedInput else {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                suppliedInput = true
                inputStatus.pointee = .haveData
                return buffer
            }
            guard status != .error, conversionError == nil else {
                samples.markFailed()
                return
            }
            samples.append(converted)
        }

        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        defer {
            if engine.isRunning { engine.stop() }
            input.removeTap(onBus: 0)
        }

        try await Task.sleep(nanoseconds: UInt64(captureDuration * 1_000_000_000))
        let result = samples.values
        guard !samples.failed else { throw VoiceAudioCaptureError.conversionFailed }
        guard result.count >= 8_000 else { throw VoiceAudioCaptureError.recordingTooShort }
        return result
    }

    private func hasMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            true
        case .denied:
            false
        case .undetermined:
            await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission {
                    continuation.resume(returning: $0)
                }
            }
        @unknown default:
            false
        }
    }
}

private final class AudioSampleBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storage: [Float] = []
    private var conversionFailed = false

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else {
            markFailed()
            return
        }
        let frameCount = Int(buffer.frameLength)
        lock.lock()
        defer { lock.unlock() }
        let count = min(frameCount, limit - storage.count)
        if count > 0 {
            storage.append(contentsOf: UnsafeBufferPointer(start: channel, count: count))
        }
    }

    func markFailed() {
        lock.lock()
        conversionFailed = true
        lock.unlock()
    }

    var values: [Float] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var failed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return conversionFailed
    }
}

private enum VoiceAudioCaptureError: LocalizedError {
    case permissionDenied
    case inputUnavailable
    case conversionFailed
    case recordingTooShort

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "Bạn chưa cấp quyền microphone. Hãy bật quyền trong Cài đặt để phân tích giọng nói."
        case .inputUnavailable:
            "Không thể truy cập microphone trên thiết bị này."
        case .conversionFailed:
            "Không thể chuyển âm thanh sang định dạng phân tích. Hãy thử lại."
        case .recordingTooShort:
            "Chưa thu được đủ âm thanh. Hãy thử nói rõ trong vài giây."
        }
    }
}
