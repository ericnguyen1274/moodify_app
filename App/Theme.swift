import SwiftUI
import CoreText

// MARK: - Font "pop" (Be Vietnam Pro, có đủ dấu tiếng Việt, co giãn theo Dynamic Type)
enum PopWeight: String {
    case medium = "BeVietnamPro-Medium", semibold = "BeVietnamPro-SemiBold"
    case bold = "BeVietnamPro-Bold", heavy = "BeVietnamPro-ExtraBold"
}

enum Pop {
    static func registerFonts() {
        let urls = ["BeVietnamPro-Medium", "BeVietnamPro-SemiBold", "BeVietnamPro-Bold", "BeVietnamPro-ExtraBold"]
            .compactMap { Bundle.main.url(forResource: $0, withExtension: "ttf") }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }
}

extension Font {
    static func pop(_ size: CGFloat, _ weight: PopWeight = .medium, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }
}

// MARK: - Màu theo tâm trạng
func vaColor(_ va: VA) -> Color {
    let hue = (235 + (va.valence + 1) / 2 * 155).truncatingRemainder(dividingBy: 360) / 360
    return Color(hue: hue, saturation: 0.6, brightness: 0.55 + (va.arousal + 1) / 2 * 0.3)
}

extension Goal {
    var title: String {
        switch self {
        case .sleep: return "Thư giãn để ngủ"
        case .energize: return "Lấy lại năng lượng"
        case .accompany: return "Cứ đồng hành với mình"
        }
    }
}

func clock(_ seconds: Double) -> String {
    let t = Int(max(0, seconds))
    return String(format: "%d:%02d", t / 60, t % 60)
}

// MARK: - Kính LED: kính mờ + viền sáng + quầng sáng. iOS 26 dùng Liquid Glass thật.
struct LedGlass: ViewModifier {
    var radius: CGFloat
    var tint: Color
    var glow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let edge = shape.strokeBorder(
            LinearGradient(colors: [.white.opacity(0.55), tint.opacity(0.4), .white.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(tint.opacity(0.18)), in: shape)
                .overlay(edge)
                .shadow(color: glow ? tint.opacity(0.35) : .clear, radius: 14, y: 4)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.05)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(edge)
                .shadow(color: glow ? tint.opacity(0.35) : .clear, radius: 14, y: 4)
        }
    }
}

extension View {
    func ledGlass(radius: CGFloat = 24, tint: Color = .purple, glow: Bool = true) -> some View {
        modifier(LedGlass(radius: radius, tint: tint, glow: glow))
    }
}

struct GlassChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.pop(14, .semibold, relativeTo: .subheadline))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12).padding(.horizontal, 10)
                .foregroundStyle(.white)
                .background {
                    if selected {
                        Capsule().fill(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing))
                            .shadow(color: .pink.opacity(0.5), radius: 10)
                    } else {
                        Color.clear.ledGlass(radius: 22, tint: .purple, glow: false)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Nền và ảnh bìa
struct AppBackground: View {
    let va: VA
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.03, blue: 0.12), Color(red: 0.09, green: 0.05, blue: 0.22)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [vaColor(va).opacity(0.5), .clear], center: .top, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color.purple.opacity(0.25), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
        }
        .animation(.easeInOut(duration: 0.6), value: va)
    }
}

/// Ảnh bìa: dùng ảnh của video YouTube nếu đã biết video, nếu không thì hiện nền màu theo tâm trạng (chỉ để trang trí)
struct TrackArt: View {
    let track: Track
    var videoID: String? = nil      // video YouTube đang phát hoặc đã chọn; có thì dùng ảnh bìa của video
    var body: some View {
        let c = vaColor(track.va)
        ZStack {
            LinearGradient(colors: [c.opacity(0.95), vaColor(VA(-track.valence * 0.5, track.arousal)).opacity(0.7), .black.opacity(0.6)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.18)).frame(width: 120, height: 120).blur(radius: 24).offset(x: -30, y: -40)
            Image(systemName: "waveform").font(.system(size: 30, weight: .bold)).foregroundStyle(.white.opacity(0.8))
            if let id = videoID ?? track.youtubeID, let url = URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg") {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() }
                }
            }
        }
        .clipped()
    }
}

struct TrackRow: View {
    let track: Track
    var trailing: AnyView? = nil
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                TrackArt(track: track).frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).font(.pop(15, .semibold, relativeTo: .subheadline)).lineLimit(1)
                    Text(track.artist).font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let trailing { trailing }
            }
            .padding(10)
            .ledGlass(radius: 20, tint: vaColor(track.va), glow: false)
        }
        .buttonStyle(.plain)
    }
}
