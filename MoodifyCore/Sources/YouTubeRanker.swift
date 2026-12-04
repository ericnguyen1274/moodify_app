import Foundation

/// Chấm điểm kết quả tìm kiếm. Không dùng lượt xem. Không khẳng định video là "chính thức":
/// chỉ ghi lại các bằng chứng có trong dữ liệu (từ khóa trong tiêu đề, tên kênh).
enum YouTubeRanker {
    /// Dưới ngưỡng này, tên bài trong tiêu đề khớp quá ít nên không tự động chọn
    static let minTitleMatch = 0.6

    private static let heavy = ["cover", "remix", "karaoke", "reaction", "slowed", "sped up", "speed up", "nightcore", "8d", "mashup", "tutorial"]
    private static let medium = ["live", "instrumental", "acoustic", "loop", "1 hour", "10 hours", "10 hour"]
    private static let light = ["lyrics", "lyric"]

    static func rank(_ videos: [YouTubeVideo], for track: Track, bad: Set<String>, region: String) -> [RankedVideo] {
        let titleTokens = SearchText.tokens(track.title)
        let artistTokens = SearchText.tokens(track.artist)
        let trackWords = Set(([track.title, track.artist] + track.tags).flatMap { SearchText.tokens($0) })
        let trackTitleFolded = SearchText.fold(track.title)
        let artistFolded = SearchText.fold(track.artist)

        var seen = Set<String>()
        var scored: [(video: RankedVideo, index: Int)] = []

        for (index, v) in videos.enumerated() {
            guard seen.insert(v.videoID).inserted else { continue }
            // Loại cứng: không nhúng được, không công khai, bị chặn ở quốc gia này
            guard v.embeddable, v.isPublic, v.isAvailable(in: region) else { continue }

            let vTokens = SearchText.tokens(v.title)
            let vSet = Set(vTokens)
            let hay = " " + vTokens.joined(separator: " ") + " "
            let channelTokens = Set(SearchText.tokens(v.channelTitle))
            var score = 0.0
            var reasons: [String] = []

            // 1) Tên bài
            let titleMatch = titleTokens.isEmpty ? 0 : Double(titleTokens.filter { vSet.contains($0) }.count) / Double(titleTokens.count)
            score += 40 * titleMatch
            if titleMatch >= 1 { reasons.append("Tiêu đề khớp tên bài") }
            if !trackTitleFolded.isEmpty, SearchText.fold(v.title).contains(trackTitleFolded) { score += 10 }

            // 2) Nghệ sĩ (trong tiêu đề hoặc tên kênh)
            let pool = vSet.union(channelTokens)
            let artistMatch = artistTokens.isEmpty ? 0 : Double(artistTokens.filter { pool.contains($0) }.count) / Double(artistTokens.count)
            score += 25 * artistMatch
            if artistMatch >= 1 { reasons.append("Có tên nghệ sĩ") }

            // 3) Bằng chứng về kênh (chỉ là gợi ý, không phải xác nhận)
            if !artistFolded.isEmpty, SearchText.fold(v.channelTitle).contains(artistFolded) {
                score += 12; reasons.append("Kênh trùng tên nghệ sĩ")
            }
            if v.channelTitle.hasSuffix(" - Topic") {
                score += 14; reasons.append("Kênh Topic do YouTube tạo cho nghệ sĩ")
            }

            // 4) Từ khóa trong tiêu đề
            if hay.contains(" official audio ") {
                score += 12; reasons.append("Tiêu đề ghi Official Audio")
            } else if hay.contains(" official music video ") || hay.contains(" official video ") || hay.contains(" official mv ") {
                score += 8; reasons.append("Tiêu đề ghi Official Video")
            }

            // 5) Phạt các biến thể (trừ khi chính bài hát có từ đó)
            var penalty = 0.0
            for (words, p) in [(heavy, 25.0), (medium, 15.0), (light, 6.0)] {
                for w in words {
                    let wTokens = SearchText.tokens(w)
                    guard hay.contains(" " + wTokens.joined(separator: " ") + " ") else { continue }
                    if wTokens.allSatisfy({ trackWords.contains($0) }) { continue }
                    penalty += p; reasons.append("Có từ “\(w)”")
                }
            }
            score -= min(penalty, 45)

            // 6) Thời lượng bất thường
            if let d = v.durationSeconds {
                if d < 60 { score -= 20; reasons.append("Quá ngắn") }
                else if d > 720 { score -= 20; reasons.append("Quá dài") }
            }

            // 7) Từng báo lỗi: đẩy xuống cuối, không tự chọn
            let isBad = bad.contains(v.videoID)
            if isBad { score -= 60; reasons.append("Từng báo lỗi khi phát") }

            scored.append((RankedVideo(video: v, score: score, reasons: reasons, isBad: isBad, titleMatch: titleMatch), index))
        }
        return scored.sorted { a, b in
            a.video.score != b.video.score ? a.video.score > b.video.score : a.index < b.index
        }.map { $0.video }
    }
}
