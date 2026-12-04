import SwiftUI

/// Quả cầu hologram: lưới kinh vĩ tuyến xoay, đường quét, đế chiếu sáng.
/// Chấm trắng là tâm trạng (valence/arousal) của người dùng; chạm hoặc kéo để đặt lại.
struct HologramOrb: View {
    @Binding var va: VA
    var onTouch: () -> Void = {}
    var showLabels = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height)
            TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { tl in
                Canvas { ctx, size in
                    draw(ctx, size, reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate)
                }
            }
            .frame(width: w, height: w)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    let c = w / 2, r = w * 0.4
                    va = VA((g.location.x - c) / r, -(g.location.y - c) / r).clamped
                    onTouch()
                }
            )
            .overlay(alignment: .top) {
                if showLabels { Text("Năng lượng cao").font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.secondary).padding(.top, 2) }
            }
            .overlay(alignment: .bottom) {
                if showLabels { Text("Năng lượng thấp").font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.secondary).padding(.bottom, 2) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ time: Double) {
        let W = size.width, c = W / 2, R = W * 0.4
        let hue = ((235 + (va.valence + 1) / 2 * 155).truncatingRemainder(dividingBy: 360)) / 360
        let bright: Double = scheme == .dark ? 1.0 : 0.62
        func col(_ a: Double) -> Color {
            Color(hue: hue, saturation: 0.85, brightness: bright).opacity(max(0, min(1, a)))
        }
        let spin = time * 0.5
        let by = c + R * 1.2

        // Quầng sáng
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [col(0.3), col(0)]), center: CGPoint(x: c, y: c),
                                       startRadius: R * 0.1, endRadius: R * 1.4))
        // Chùm sáng từ đế
        var beam = Path()
        beam.move(to: CGPoint(x: c - R * 0.55, y: by))
        beam.addLine(to: CGPoint(x: c + R * 0.55, y: by))
        beam.addLine(to: CGPoint(x: c + R * 0.9, y: c + R * 0.6))
        beam.addLine(to: CGPoint(x: c - R * 0.9, y: c + R * 0.6))
        beam.closeSubpath()
        ctx.fill(beam, with: .linearGradient(Gradient(colors: [col(0.24), col(0)]),
                                             startPoint: CGPoint(x: 0, y: by), endPoint: CGPoint(x: 0, y: c)))
        // Vòng đế
        for i in 0..<3 {
            let rx = R * (0.55 + 0.25 * Double(i)), ry = R * (0.09 + 0.04 * Double(i))
            ctx.stroke(Path(ellipseIn: CGRect(x: c - rx, y: by - ry, width: 2 * rx, height: 2 * ry)),
                       with: .color(col(0.6 - 0.15 * Double(i))), lineWidth: 1.5)
        }

        // Lưới kinh vĩ tuyến (phía trước sáng, phía sau mờ)
        func pt(_ la: Double, _ lo: Double) -> (Double, Double, Double) {
            let l = lo + spin
            return (cos(la) * sin(l), sin(la), cos(la) * cos(l))
        }
        func seg(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) {
            let z = (a.2 + b.2) / 2
            var p = Path()
            p.move(to: CGPoint(x: c + a.0 * R, y: c - a.1 * R))
            p.addLine(to: CGPoint(x: c + b.0 * R, y: c - b.1 * R))
            ctx.stroke(p, with: .color(col(0.08 + 0.62 * (z + 1) / 2)), lineWidth: z > 0 ? 1.2 : 0.7)
        }
        let d2r = Double.pi / 180
        for k in 0..<12 {
            let lo = Double(k) * 30 * d2r
            var prev = pt(-90 * d2r, lo)
            var la = -84.0
            while la <= 90 { let q = pt(la * d2r, lo); seg(prev, q); prev = q; la += 6 }
        }
        for la in stride(from: -60.0, through: 60.0, by: 30.0) {
            var prev = pt(la * d2r, 0)
            var lo = 6.0
            while lo <= 360 { let q = pt(la * d2r, lo * d2r); seg(prev, q); prev = q; lo += 6 }
        }

        // Đường quét ngang và dải sáng chạy
        var cl = ctx
        cl.clip(to: Path(ellipseIn: CGRect(x: c - R, y: c - R, width: 2 * R, height: 2 * R)))
        var y = c - R
        while y < c + R { cl.fill(Path(CGRect(x: c - R, y: y, width: 2 * R, height: 1)), with: .color(col(0.07))); y += 4 }
        let sy = c - R + (time * 0.17).truncatingRemainder(dividingBy: 1) * 2 * R
        cl.fill(Path(CGRect(x: c - R, y: sy - 18, width: 2 * R, height: 36)),
                with: .linearGradient(Gradient(colors: [col(0), col(0.35), col(0)]),
                                      startPoint: CGPoint(x: 0, y: sy - 18), endPoint: CGPoint(x: 0, y: sy + 18)))
        ctx.stroke(Path(ellipseIn: CGRect(x: c - R, y: c - R, width: 2 * R, height: 2 * R)),
                   with: .color(col(0.8)), lineWidth: 1.5)

        // Điểm tâm trạng
        let mx = c + va.valence * R, my = c - va.arousal * R
        var drop = Path()
        drop.move(to: CGPoint(x: mx, y: my)); drop.addLine(to: CGPoint(x: mx, y: by))
        ctx.stroke(drop, with: .color(col(0.6)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
        let pr = (time * 0.7).truncatingRemainder(dividingBy: 1)
        let pulse = 10 + pr * 22
        ctx.stroke(Path(ellipseIn: CGRect(x: mx - pulse, y: my - pulse, width: 2 * pulse, height: 2 * pulse)),
                   with: .color(col(0.8 * (1 - pr))), lineWidth: 2)
        var m = ctx
        m.addFilter(.shadow(color: col(1), radius: 12))
        let dot = Path(ellipseIn: CGRect(x: mx - 8, y: my - 8, width: 16, height: 16))
        m.fill(dot, with: .color(.white))
        ctx.stroke(dot, with: .color(col(1)), lineWidth: 2)
    }
}

/// Quầng sáng nền đổi màu theo tâm trạng
struct MoodGlow: View {
    let va: VA
    var body: some View {
        RadialGradient(colors: [vaColor(va).opacity(0.45), .clear], center: .top, startRadius: 0, endRadius: 520)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: va)
    }
}
