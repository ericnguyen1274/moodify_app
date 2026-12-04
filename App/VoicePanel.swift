import SwiftUI

struct VoicePanel: View {
    @Environment(AppModel.self) private var model
    @State private var isAnalyzing = false
    @State private var status: String?
    @State private var analysisTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isAnalyzing ? "waveform" : "mic.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            VStack(alignment: .leading, spacing: 4) {
                Text("Phân tích ngữ điệu giọng nói")
                    .font(.pop(14, .semibold, relativeTo: .subheadline))
                Text(status ?? "Chạm để ghi 3 giây. Âm thanh được phân tích trên máy, không chép lời.")
                    .font(.pop(12)).foregroundStyle(.white.opacity(0.7))
                if #available(iOS 18.0, *) {
                    Button(isAnalyzing ? "Đang phân tích…" : "Phân tích giọng nói") {
                        startAnalysis()
                    }
                    .font(.pop(13, .semibold))
                    .disabled(isAnalyzing)
                } else {
                    Text("Phân tích giọng nói cần iOS 18 trở lên.")
                        .font(.pop(12)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .ledGlass(radius: 24, tint: .purple, glow: false)
        .onDisappear { analysisTask?.cancel() }
    }

    @available(iOS 18.0, *)
    private func startAnalysis() {
        guard analysisTask == nil else { return }
        isAnalyzing = true
        status = "Đang nghe trong 3 giây…"
        analysisTask = Task { @MainActor in
            defer {
                isAnalyzing = false
                analysisTask = nil
            }
            do {
                let samples = try await VoiceAudioCapture().record()
                try Task.checkCancellation()
                let estimate = try await VoiceEmotionAnalyzer.shared.analyze(samples: samples)
                try Task.checkCancellation()
                guard let va = estimate.va else {
                    status = "Chưa nhận ra sắc thái rõ. Bạn có thể nhập hoặc chỉnh cảm xúc bằng tay."
                    return
                }
                model.cur = va
                model.confidence = estimate.confidence
                model.userAdjusted = false
                status = "Nghe thấy giọng \(estimate.emotion.title) (\(Int(estimate.confidence * 100))%). Bạn có thể chỉnh kết quả."
            } catch is CancellationError {
                status = nil
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
