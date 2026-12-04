import SwiftUI
import UIKit

struct PopButton: View {
    let title: String
    var prominent = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.pop(16, .bold, relativeTo: .body))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15).padding(.horizontal, 12)
                .foregroundStyle(.white)
                .background {
                    if prominent {
                        Capsule().fill(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing))
                            .shadow(color: .pink.opacity(0.5), radius: 12, y: 4)
                    } else {
                        Color.clear.ledGlass(radius: 26, tint: .purple, glow: false)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

struct BackButton: View {
    var systemImage = "chevron.left"
    var label = "Quay lại"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 16, weight: .bold))
                .frame(width: 44, height: 44)
                .ledGlass(radius: 22, tint: .purple, glow: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Thanh kéo "swipe to start" như ảnh tham khảo
struct SlideToStart: View {
    let label: String
    let onComplete: () -> Void
    @State private var drag: CGFloat = 0
    private let knob: CGFloat = 56

    var body: some View {
        GeometryReader { geo in
            let maxX = max(1, geo.size.width - knob - 8)
            ZStack(alignment: .leading) {
                Text(label)
                    .font(.pop(16, .semibold))
                    .frame(maxWidth: .infinity)
                    .opacity(1 - Double(drag / maxX))
                Circle()
                    .fill(LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: knob, height: knob)
                    .overlay(Image(systemName: "arrow.right").font(.system(size: 20, weight: .bold)).foregroundStyle(.white))
                    .shadow(color: .pink.opacity(0.6), radius: 10)
                    .padding(4)
                    .offset(x: drag)
                    .gesture(
                        DragGesture()
                            .onChanged { drag = min(max(0, $0.translation.width), maxX) }
                            .onEnded { _ in
                                if drag > maxX * 0.8 {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    onComplete()
                                } else {
                                    withAnimation(.spring) { drag = 0 }
                                }
                            }
                    )
            }
        }
        .frame(height: 64)
        .ledGlass(radius: 32, tint: .purple)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onComplete() }
    }
}

struct JourneyPath: View {
    let tracks: [Track]
    let current: Int
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 12
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func pos(_ t: Track) -> CGPoint { CGPoint(x: c.x + t.valence * r, y: c.y - t.arousal * r) }
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                       with: .color(.white.opacity(0.25)), lineWidth: 1)
            var line = Path()
            for (i, t) in tracks.enumerated() {
                if i == 0 { line.move(to: pos(t)) } else { line.addLine(to: pos(t)) }
            }
            ctx.stroke(line, with: .color(.white.opacity(0.5)),
                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 5]))
            for (i, t) in tracks.enumerated() {
                let p = pos(t)
                let rad: CGFloat = i == current ? 9 : 5
                let dot = Path(ellipseIn: CGRect(x: p.x - rad, y: p.y - rad, width: 2 * rad, height: 2 * rad))
                ctx.fill(dot, with: .color(vaColor(t.va)))
                if i == current { ctx.stroke(dot, with: .color(.white), lineWidth: 2) }
            }
        }
        .frame(height: 190)
        .accessibilityHidden(true)
    }
}
