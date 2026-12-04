import CoreML
import Foundation

@available(iOS 18.0, *)
actor VoiceEmotionAnalyzer {
    static let shared = VoiceEmotionAnalyzer()

    private var model: MLModel?

    func analyze(samples: [Float]) throws -> VoiceEmotionEstimate {
        guard (8_000...160_000).contains(samples.count) else {
            throw VoiceEmotionAnalysisError.invalidDuration
        }

        let squareMean = samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count)
        let decibels = 20 * log10(sqrt(squareMean))
        guard decibels.isFinite, decibels >= -42 else {
            throw VoiceEmotionAnalysisError.audioTooQuiet
        }

        let input = try MLMultiArray(
            shape: [NSNumber(value: 1), NSNumber(value: samples.count)],
            dataType: .float32
        )
        guard let source = samples.withUnsafeBufferPointer({ $0.baseAddress }) else {
            throw VoiceEmotionAnalysisError.invalidDuration
        }
        input.dataPointer.bindMemory(to: Float.self, capacity: samples.count)
            .update(from: source, count: samples.count)

        let provider = try MLDictionaryFeatureProvider(dictionary: ["audio": input])
        let output = try loadModel().prediction(from: provider)
        guard let values = output.featureValue(for: "probs")?.multiArrayValue,
              let estimate = VoiceEmotionClassifier.classify(
                probabilities: (0..<values.count).map { values[$0].doubleValue }
              )
        else {
            throw VoiceEmotionAnalysisError.invalidPrediction
        }
        return estimate
    }

    private func loadModel() throws -> MLModel {
        if let model { return model }
        guard let url = Bundle.main.url(forResource: "Emotion2Vec8bit", withExtension: "mlmodelc") else {
            throw VoiceEmotionAnalysisError.modelMissing
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        let loadedModel = try MLModel(contentsOf: url, configuration: configuration)
        model = loadedModel
        return loadedModel
    }
}

private enum VoiceEmotionAnalysisError: LocalizedError {
    case invalidDuration
    case audioTooQuiet
    case modelMissing
    case invalidPrediction

    var errorDescription: String? {
        switch self {
        case .invalidDuration:
            "Đoạn ghi âm cần dài từ 0,5 đến 10 giây."
        case .audioTooQuiet:
            "Âm thanh quá nhỏ hoặc gần như im lặng. Hãy thử nói rõ hơn."
        case .modelMissing:
            "Không tìm thấy model phân tích giọng nói trong ứng dụng."
        case .invalidPrediction:
            "Model chưa trả về kết quả cảm xúc hợp lệ."
        }
    }
}
