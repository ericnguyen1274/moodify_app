import SwiftUI
import SwiftData

struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \LikedTrack.likedAt, order: .reverse) private var liked: [LikedTrack]

    private var tracks: [Track] { liked.compactMap { model.track($0.trackID) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Bài bạn\nđã thích").font(.pop(34, .heavy, relativeTo: .largeTitle))
                if tracks.isEmpty {
                    Text("Chưa có bài nào. Bấm biểu tượng trái tim khi đang nghe để lưu bài vào đây.")
                        .font(.pop(14)).foregroundStyle(.secondary)
                } else {
                    PopButton(title: "Phát tất cả (\(tracks.count) bài)") { model.startPlan(tracks, title: "Yêu thích") }
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t, trailing: AnyView(Image(systemName: "heart.fill").foregroundStyle(Color.pink))) {
                            model.startPlan(Array(tracks[i...]) + Array(tracks[..<i]), title: "Yêu thích")
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 190)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}
