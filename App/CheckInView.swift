import SwiftUI

/// Chế độ 2: người dùng nói hoặc gõ, app ước lượng V-A từ nội dung chữ rồi tạo playlist
struct CheckInView: View {
    @Environment(AppModel.self) private var model
    let onClose: () -> Void
    @State private var text = ""
    @State private var feedback: String?
    private let slots = ["21:30", "22:30", "23:30"]

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { BackButton(action: onClose); Spacer() }

                Text("Hôm nay bạn ở đâu\ntrên quả cầu này?")
                    .font(.pop(28, .heavy, relativeTo: .title))

                VoicePanel()

                // Hoặc gõ chữ
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hoặc gõ vài dòng").font(.pop(14, .semibold, relativeTo: .subheadline)).foregroundStyle(.white.opacity(0.7))
                    TextField("Hôm nay của bạn thế nào…", text: $text, axis: .vertical)
                        .lineLimit(2...5).font(.pop(16))
                    PopButton(title: "Đọc cảm xúc", prominent: false) { analyze(text) }
                }
                .padding(14)
                .ledGlass(radius: 22, tint: .purple, glow: false)

                HologramOrb(va: $model.cur) { model.confidence = 1; model.userAdjusted = true }
                    .frame(maxWidth: 360)
                    .frame(maxWidth: .infinity)

                // Kết quả: luôn ở dạng "đúng không?", người dùng xác nhận hoặc chỉnh
                VStack(alignment: .leading, spacing: 10) {
                    Text(VADescriber.sentence(for: model.cur, confidence: model.confidence))
                        .font(.pop(16, .semibold, relativeTo: .callout))
                    gauge("Năng lượng", value: (model.cur.arousal + 1) / 2, tint: .cyan)
                    gauge("Nhẹ lòng", value: (model.cur.valence + 1) / 2, tint: .pink)
                    HStack(spacing: 8) {
                        GlassChip(title: "Đúng rồi ✓", selected: model.confidence >= 1 && feedback == nil) {
                            model.confidence = 1; feedback = nil
                        }
                        GlassChip(title: "Chưa đúng", selected: feedback != nil) {
                            feedback = "Bạn kéo chấm trên quả cầu hoặc chọn biểu tượng bên dưới để chỉnh nhé."
                            model.userAdjusted = true
                        }
                    }
                    if let feedback { Text(feedback).font(.pop(12)).foregroundStyle(.white.opacity(0.7)) }
                }
                .padding(16)
                .ledGlass(radius: 24, tint: vaColor(model.cur))

                HStack {
                    ForEach(Array(VADescriber.quickPicks.enumerated()), id: \.offset) { _, p in
                        Button { model.cur = p.va; model.confidence = 1; model.userAdjusted = true } label: {
                            Text(p.emoji).font(.system(size: 28)).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6).padding(.horizontal, 8)
                .ledGlass(radius: 24, tint: .purple, glow: false)

                Text("Bạn muốn đi đến đâu?").font(.pop(18, .bold, relativeTo: .title3))
                VStack(spacing: 8) {
                    ForEach(Goal.allCases, id: \.self) { g in
                        GlassChip(title: g.title, selected: model.goal == g) { model.goal = g }
                    }
                }

                Text("Giờ nghe").font(.pop(18, .bold, relativeTo: .title3))
                HStack(spacing: 8) {
                    ForEach(slots, id: \.self) { s in
                        GlassChip(title: s, selected: model.timeSlot == s) { model.timeSlot = s }
                    }
                }

                if let error = model.moodPlaylistError {
                    Text(error).font(.pop(13)).foregroundStyle(.orange)
                }
                PopButton(title: model.isGeneratingMoodPlaylist ? "Đang tìm nhạc trên YouTube…" : "Tạo playlist cho tối nay") {
                    Task {
                        if await model.playMood(model.cur, name: "Hành trình tối nay", goal: model.goal) {
                            onClose()
                        }
                    }
                }
                .disabled(model.isGeneratingMoodPlaylist)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 190)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func gauge(_ title: String, value: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.white.opacity(0.65))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(tint).frame(width: max(6, g.size.width * CGFloat(min(1, max(0, value)))))
                        .shadow(color: tint.opacity(0.8), radius: 6)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(value * 100)) phần trăm")
    }

    private func analyze(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if CrisisDetector().needsSupport(t) { model.showSupport = true; return }
        feedback = nil
        Task {
            let est = await KeywordAnalyzer().analyze(t)
            await MainActor.run {
                model.cur = est.va
                model.confidence = est.confidence
                model.userAdjusted = false
            }
        }
    }
}
