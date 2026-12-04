import SwiftUI

/// Hologram 3D kiểu trị liệu: hai lớp cầu lưới xoay ngược chiều, nhịp thở chậm 6 giây,
/// hạt sáng trôi lên và gợn sóng dưới đáy. Từ từ hiện ra trong `revealDuration` giây.
struct CalmHologram: View {
    var revealDuration: Double = 5
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { tl in
            let t = reduceMotion ? revealDuration + 10 : tl.date.timeIntervalSince(start)
            Canvas { ctx, size in draw(ctx, size, t) }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func frac(_ v: Double) -> Double { v - floor(v) }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        let W = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let x0 = min(1, t / revealDuration)
        let rev = x0 * x0 * (3 - 2 * x0)                         // hiện ra mượt
        let breath = 1 + 0.035 * sin(t * 2 * .pi / 6)            // nhịp thở 6 giây
        let R = W * 0.36 * (0.82 + 0.18 * rev) * breath

        // màu pastel dịu: xanh ngọc → tím nhạt → hồng nhạt theo chiều ngang
        func col(_ x: Double, _ a: Double) -> Color {
            Color(hue: 0.50 + 0.38 * min(1, max(0, x)), saturation: 0.42, brightness: 1).opacity(max(0, min(1, a)))
        }

        // quầng sáng thở
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [col(0.5, 0.34 * rev * (0.85 + 0.15 * sin(t * 2 * .pi / 6))), col(0.5, 0)]),
                                       center: c, startRadius: 0, endRadius: R * 1.5))

        // gợn sóng dưới đáy
        let baseY = c.y + R * 1.22
        for i in 0..<3 {
            let ph = frac(t / 6 + Double(i) / 3)
            let rx = R * (0.45 + 0.95 * ph), ry = rx * 0.16
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rx, y: baseY - ry, width: 2 * rx, height: 2 * ry)),
                       with: .color(col(0.5, (1 - ph) * 0.35 * rev)), lineWidth: 1.2)
        }

        // một lớp cầu lưới 3D
        func sphere(_ r: Double, _ spin: Double, _ tilt: Double, _ meridians: Int, _ alpha: Double) {
            func pt(_ la: Double, _ lo: Double) -> (Double, Double, Double) {
                let l = lo + spin
                let x = cos(la) * sin(l), y0 = sin(la), z0 = cos(la) * cos(l)
                return (x, y0 * cos(tilt) - z0 * sin(tilt), y0 * sin(tilt) + z0 * cos(tilt))
            }
            func seg(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) {
                let z = (a.2 + b.2) / 2
                let xm = ((a.0 + b.0) / 2 + 1) / 2
                var p = Path()
                p.move(to: CGPoint(x: c.x + a.0 * r, y: c.y - a.1 * r))
                p.addLine(to: CGPoint(x: c.x + b.0 * r, y: c.y - b.1 * r))
                ctx.stroke(p, with: .color(col(xm, alpha * (0.10 + 0.6 * (z + 1) / 2))), lineWidth: z > 0 ? 1.1 : 0.6)
            }
            let d2r = Double.pi / 180
            for k in 0..<meridians {
                let lo = Double(k) * 2 * Double.pi / Double(meridians)
                var prev = pt(-90 * d2r, lo)
                var la = -82.0
                while la <= 90 { let q = pt(la * d2r, lo); seg(prev, q); prev = q; la += 8 }
            }
            for la in stride(from: -60.0, through: 60.0, by: 30.0) {
                var prev = pt(la * d2r, 0)
                var lo = 8.0
                while lo <= 360 { let q = pt(la * d2r, lo * d2r); seg(prev, q); prev = q; lo += 8 }
            }
        }
        sphere(R, t * 0.25, 0.38, max(2, Int(rev * 10)), rev)
        sphere(R * 0.62, -t * 0.4, -0.3, max(2, Int(rev * 6)), rev * 0.9)

        // lõi sáng
        var core = ctx
        core.addFilter(.shadow(color: col(0.5, 0.9), radius: 16))
        let cr = R * 0.07 * (1 + 0.3 * sin(t * 2 * .pi / 6))
        core.fill(Path(ellipseIn: CGRect(x: c.x - cr, y: c.y - cr, width: 2 * cr, height: 2 * cr)),
                  with: .color(.white.opacity(0.75 * rev)))

        // hạt sáng trôi lên
        for i in 0..<36 {
            let s = Double(i)
            let rx = frac(sin(s * 12.9898) * 43758.5453)
            let ry = frac(sin(s * 78.233) * 12345.678)
            let speed = 0.03 + 0.05 * frac(sin(s * 3.1) * 999)
            let ph = frac(ry + t * speed)
            let x = c.x + (rx - 0.5) * W * 0.95 + sin(t * 0.5 + s) * 8
            let y = c.y + W * 0.5 - ph * W
            let r = 1 + 2 * frac(sin(s * 5.7) * 321)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                     with: .color(col(rx, sin(ph * .pi) * 0.7 * rev)))
        }
    }
}

struct CalmBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.10),
                                    Color(red: 0.05, green: 0.10, blue: 0.20),
                                    Color(red: 0.07, green: 0.06, blue: 0.20)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hue: 0.52, saturation: 0.5, brightness: 0.8).opacity(0.22), .clear],
                           center: .center, startRadius: 0, endRadius: 420)
        }
    }
}
