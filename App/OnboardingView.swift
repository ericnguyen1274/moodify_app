import SwiftUI

/// Trang chào: hologram 3D từ từ hiện ra cùng nhịp thở, rồi tới câu nói về cuộc sống và thanh kéo để bắt đầu.
/// Ứng dụng không có tài khoản đăng nhập: không cần email hay mật khẩu, mọi dữ liệu nằm trên máy.
struct OnboardingView: View {
    let onStart: () -> Void

    private enum Stage { case intro, quote }
    @State private var stage: Stage = .intro
    @State private var breathText = "Hít vào…"
    @State private var showLine1 = false
    @State private var showLine2 = false
    @State private var showSlider = false
    @State private var skipped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var quoteB: AttributedString {
        var a = AttributedString("có nốt trầm lặng lẽ để làm nổi bật những nốt bổng mai sau")
        if let r = a.range(of: "nốt trầm") { a[r].foregroundColor = Color(hue: 0.52, saturation: 0.45, brightness: 1) }
        if let r = a.range(of: "nốt bổng") { a[r].foregroundColor = Color(hue: 0.88, saturation: 0.40, brightness: 1) }
        return a
    }

    var body: some View {
        GeometryReader { geo in
            let big = max(160, min(geo.size.width - 48, geo.size.height * 0.46, 380))
            let small = max(110, min(geo.size.width * 0.5, geo.size.height * 0.22, 200))
            ZStack {
                CalmBackground().ignoresSafeArea()
                VStack(spacing: 18) {
                    Text("moodify")
                        .font(.pop(22, .heavy, relativeTo: .title2))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(color: Color(hue: 0.55, saturation: 0.5, brightness: 1).opacity(0.7), radius: 10)
                        .opacity(stage == .quote ? 1 : 0)
                        .padding(.top, 6)

                    Spacer(minLength: 0)

                    CalmHologram()
                        .frame(width: stage == .intro ? big : small, height: stage == .intro ? big : small)

                    if stage == .intro {
                        Text(breathText)
                            .font(.pop(18, .medium, relativeTo: .title3))
                            .foregroundStyle(.white.opacity(0.75))
                            .transition(.opacity)
                    } else {
                        VStack(spacing: 14) {
                            Text("Cuộc sống cũng như một bản nhạc,")
                                .opacity(showLine1 ? 1 : 0).offset(y: showLine1 ? 0 : 10)
                            Text(quoteB)
                                .opacity(showLine2 ? 1 : 0).offset(y: showLine2 ? 0 : 10)
                        }
                        .font(.pop(22, .semibold, relativeTo: .title2))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineSpacing(6)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 6)
                    }

                    Spacer(minLength: 0)

                    VStack(spacing: 10) {
                        SlideToStart(label: "kéo để bắt đầu", onComplete: onStart)
                            .opacity(showSlider ? 1 : 0)
                            .allowsHitTesting(showSlider)
                        Text("Không cần tài khoản. Cảm xúc của bạn không rời khỏi máy.")
                            .font(.pop(12, .medium, relativeTo: .caption))
                            .foregroundStyle(.white.opacity(showSlider ? 0.55 : 0))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
            .onTapGesture { skipAhead() }
        }
        .task { await runSequence() }
    }

    /// Chạm để bỏ qua phần chờ
    private func skipAhead() {
        skipped = true
        withAnimation(.easeInOut(duration: 0.8)) {
            stage = .quote; showLine1 = true; showLine2 = true; showSlider = true
        }
    }

    private func isSkipped() async -> Bool { await MainActor.run { skipped } }

    private func runSequence() async {
        if reduceMotion { await MainActor.run { skipAhead() }; return }
        try? await Task.sleep(for: .seconds(2.8))
        if await isSkipped() { return }
        await MainActor.run { withAnimation(.easeInOut(duration: 1)) { breathText = "Thở ra…" } }
        try? await Task.sleep(for: .seconds(2.8))
        if await isSkipped() { return }
        await MainActor.run { withAnimation(.easeInOut(duration: 1.4)) { stage = .quote } }
        try? await Task.sleep(for: .seconds(1.2))
        if await isSkipped() { return }
        await MainActor.run { withAnimation(.easeInOut(duration: 1.8)) { showLine1 = true } }
        try? await Task.sleep(for: .seconds(2.4))
        if await isSkipped() { return }
        await MainActor.run { withAnimation(.easeInOut(duration: 1.8)) { showLine2 = true } }
        try? await Task.sleep(for: .seconds(3.0))
        if await isSkipped() { return }
        await MainActor.run { withAnimation(.easeInOut(duration: 1.0)) { showSlider = true } }
    }
}
