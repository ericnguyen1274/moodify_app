import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    private enum Route { case home, checkIn, space }
    @State private var route: Route = .home

    private let moods: [(name: String, emoji: String, va: VA)] = [
        ("Mệt", "😴", VA(-0.2, -0.7)), ("Buồn", "😢", VA(-0.6, -0.4)), ("Căng thẳng", "😠", VA(-0.5, 0.6)),
        ("Bình yên", "🙂", VA(0.4, -0.3)), ("Vui", "🤩", VA(0.7, 0.6)),
    ]

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Chào buổi sáng" : (h < 18 ? "Chào buổi chiều" : "Chào buổi tối")
    }

    var body: some View {
        switch route {
        case .checkIn:
            CheckInView { withAnimation(.easeInOut) { route = .home } }.transition(.move(edge: .bottom))
        case .space:
            PrivateSpaceView { withAnimation(.easeInOut) { route = .home } }.transition(.move(edge: .trailing))
        case .home:
            home
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting).font(.pop(15, .medium, relativeTo: .subheadline)).foregroundStyle(.secondary)
                    Text("Hôm nay bạn\nthế nào?").font(.pop(34, .heavy, relativeTo: .largeTitle))
                }

                // Chế độ 2: để Moodify nghe bạn
                Button { withAnimation(.easeInOut) { route = .checkIn } } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Để Moodify nghe bạn").font(.pop(20, .heavy, relativeTo: .title3))
                            Text("Nói vài giây để Moodify phân tích ngữ điệu, hoặc nhập cảm xúc bằng chữ. Không chép lời; mọi thứ chạy trên máy.")
                                .font(.pop(13)).foregroundStyle(.white.opacity(0.75))
                            HStack(spacing: 6) { Text("Bắt đầu"); Image(systemName: "arrow.right") }
                                .font(.pop(14, .bold)).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing)))
                        }
                        Spacer(minLength: 0)
                        HologramOrb(va: .constant(VA(0.3, 0.2)), showLabels: false)
                            .frame(width: 100, height: 100)
                            .allowsHitTesting(false)
                    }
                    .padding(18)
                    .ledGlass(radius: 28, tint: .pink)
                }
                .buttonStyle(.plain)

                // Chọn nhanh tâm trạng
                VStack(alignment: .leading, spacing: 10) {
                    Text("Chọn nhanh tâm trạng").font(.pop(18, .bold, relativeTo: .title3))
                    if model.isGeneratingMoodPlaylist {
                        Text("Đang tìm nhạc phù hợp trên YouTube…").font(.pop(13)).foregroundStyle(.secondary)
                    }
                    if let error = model.moodPlaylistError {
                        Text(error).font(.pop(13)).foregroundStyle(.orange)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(moods, id: \.name) { m in
                                Button { Task { await model.playMood(m.va, name: m.name) } } label: {
                                    VStack(spacing: 6) {
                                        Text(m.emoji).font(.system(size: 30)).frame(width: 64, height: 64)
                                            .background(Circle().fill(vaColor(m.va).opacity(0.35)))
                                            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), vaColor(m.va)],
                                                                                          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2))
                                            .shadow(color: vaColor(m.va).opacity(0.6), radius: 10)
                                        Text(m.name).font(.pop(12, .semibold, relativeTo: .caption))
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(model.isGeneratingMoodPlaylist)
                            }
                        }
                        .padding(.vertical, 8).padding(.horizontal, 2)
                    }
                }

                // Chế độ 1: không gian riêng tư
                Button { withAnimation(.easeInOut) { route = .space } } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bạn muốn không gian riêng tư?").font(.pop(20, .heavy, relativeTo: .title3))
                                .multilineTextAlignment(.leading)
                            Text("Tự chọn nhạc theo ý bạn: playlist có sẵn hoặc tìm từng bài. Không cần kể gì về cảm xúc.")
                                .font(.pop(13)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.leading)
                            HStack(spacing: 6) { Text("Vào không gian riêng"); Image(systemName: "arrow.right") }
                                .font(.pop(14, .bold)).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(LinearGradient(colors: [.indigo, .purple], startPoint: .leading, endPoint: .trailing)))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "lock.fill").font(.system(size: 30, weight: .semibold))
                            .frame(width: 72, height: 72)
                            .background(Circle().fill(Color.indigo.opacity(0.35)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                    }
                    .padding(18)
                    .ledGlass(radius: 28, tint: .indigo)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 190)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}
