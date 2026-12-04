import SwiftUI
import UIKit

/// Đĩa nhạc: tự quay khi đang phát. Xoay đĩa bằng ngón tay để chuyển bài
/// (theo chiều kim đồng hồ là bài kế, ngược lại là bài trước; mỗi 60° chuyển một bài).
struct VinylDisc: View {
    let track: Track
    var coverVideoID: String? = nil      // video YouTube đang phát; ảnh bìa lấy từ đây
    let playing: Bool
    let onStep: (Int) -> Void

    @State private var angle = 0.0
    @State private var lastTouch: Double?
    @State private var acc = 0.0
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height)
            TimelineView(.animation(minimumInterval: nil, paused: reduceMotion || !playing)) { tl in
                Canvas { ctx, size in draw(ctx, size) }
                    .onChange(of: tl.date) { old, new in
                        if playing && !dragging && !reduceMotion { angle += new.timeIntervalSince(old) * 0.85 }
                    }
            }
            .frame(width: w, height: w)
            .overlay {
                // Ảnh bìa nằm trên nhãn đĩa và quay cùng đĩa (cần bài có YouTube ID)
                if let id = coverVideoID, let url = URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg") {
                    let lab = w * 0.46 * 0.34 * 2
                    ZStack {
                        AsyncImage(url: url) { phase in
                            if let img = phase.image { img.resizable().scaledToFill() } else { Color.clear }
                        }
                        .frame(width: lab, height: lab)
                        .clipShape(Circle())
                        .rotationEffect(.radians(angle))
                        Circle().fill(Color(red: 0.08, green: 0.06, blue: 0.16)).frame(width: w * 0.046, height: w * 0.046)
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Circle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let c = w / 2
                        let a = atan2(g.location.y - c, g.location.x - c)
                        dragging = true
                        if let last = lastTouch {
                            var d = a - last
                            if d > .pi { d -= 2 * .pi }
                            if d < -.pi { d += 2 * .pi }
                            angle += d
                            acc += d
                            if abs(acc) > .pi / 3 {
                                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                                onStep(acc > 0 ? 1 : -1)
                                acc = 0
                            }
                        }
                        lastTouch = a
                    }
                    .onEnded { _ in lastTouch = nil; dragging = false; acc = 0 }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let W = size.width, c = W / 2, R = W * 0.46
        let h = ((235 + (track.valence + 1) / 2 * 155).truncatingRemainder(dividingBy: 360)) / 360
        let tint = Color(hue: h, saturation: 0.8, brightness: 0.95)

        ctx.fill(Path(ellipseIn: CGRect(x: c - R * 1.12, y: c - R * 1.12, width: R * 2.24, height: R * 2.24)),
                 with: .radialGradient(Gradient(colors: [tint.opacity(0.4), tint.opacity(0)]),
                                       center: CGPoint(x: c, y: c), startRadius: R * 0.85, endRadius: R * 1.12))

        var d = ctx
        d.translateBy(x: c, y: c)
        d.rotate(by: .radians(angle))
        d.fill(Path(ellipseIn: CGRect(x: -R, y: -R, width: 2 * R, height: 2 * R)),
               with: .color(Color(red: 0.08, green: 0.06, blue: 0.16)))
        var r = R * 0.4
        var n = 0
        while r < R * 0.93 {
            d.stroke(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                     with: .color(tint.opacity(n % 2 == 0 ? 0.06 : 0.11)), lineWidth: 1)
            r += R * 0.03; n += 1
        }
        for k in 0..<24 {
            let a = Double(k) * .pi / 12
            let inner = k % 6 == 0 ? 0.92 : 0.955
            var p = Path()
            p.move(to: CGPoint(x: sin(a) * R * 0.99, y: -cos(a) * R * 0.99))
            p.addLine(to: CGPoint(x: sin(a) * R * inner, y: -cos(a) * R * inner))
            d.stroke(p, with: .color(tint.opacity(0.8)), lineWidth: 2)
        }
        let lab = R * 0.34
        d.fill(Path(ellipseIn: CGRect(x: -lab, y: -lab, width: 2 * lab, height: 2 * lab)), with: .color(vaColor(track.va)))
        d.fill(Path(ellipseIn: CGRect(x: -R * 0.035, y: -R * 0.25 - R * 0.035, width: R * 0.07, height: R * 0.07)),
               with: .color(.white.opacity(0.9)))
        d.fill(Path(ellipseIn: CGRect(x: -R * 0.05, y: -R * 0.05, width: R * 0.1, height: R * 0.1)),
               with: .color(Color(red: 0.08, green: 0.06, blue: 0.16)))

        // Ánh phản chiếu cố định (không xoay theo đĩa)
        var ring = Path()
        ring.addEllipse(in: CGRect(x: c - R, y: c - R, width: 2 * R, height: 2 * R))
        ring.addEllipse(in: CGRect(x: c - R * 0.36, y: c - R * 0.36, width: R * 0.72, height: R * 0.72))
        let stops: [Gradient.Stop] = [
            .init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.24), location: 0.1),
            .init(color: .white.opacity(0), location: 0.22), .init(color: .white.opacity(0), location: 0.5),
            .init(color: .white.opacity(0.24), location: 0.6), .init(color: .white.opacity(0), location: 0.72),
            .init(color: .white.opacity(0), location: 1),
        ]
        ctx.fill(ring, with: .conicGradient(Gradient(stops: stops), center: CGPoint(x: c, y: c), angle: .radians(0.6)),
                 style: FillStyle(eoFill: true))
    }
}
