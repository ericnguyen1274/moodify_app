import Foundation

/// Hồ sơ gu nghe, được tính ngay trên máy từ những bài người dùng đã thích, đã bỏ qua và đã nghe gần đây.
struct TasteProfile {
    var center: VA?                              // trung bình V-A của các bài đã thích
    var tagAffinity: [String: Double] = [:]      // nhãn nào được thích nhiều (0...1)
    var artists: Set<String> = []                // nghệ sĩ của các bài đã thích (chữ thường)
    var liked: Set<String> = []
    var skipped: Set<String> = []
    var recent: [String] = []                    // bài vừa phát, mới nhất ở cuối

    static let empty = TasteProfile()
    var hasTaste: Bool { liked.count >= 3 }

    static func build(catalog: Catalog, liked: Set<String>, skipped: Set<String>, recent: [String]) -> TasteProfile {
        var p = TasteProfile()
        p.liked = liked; p.skipped = skipped; p.recent = recent
        let likedTracks = liked.compactMap { catalog.track($0) }
        guard !likedTracks.isEmpty else { return p }
        let n = Double(likedTracks.count)
        p.center = VA(likedTracks.map(\.valence).reduce(0, +) / n, likedTracks.map(\.arousal).reduce(0, +) / n)
        var counts: [String: Int] = [:]
        for t in likedTracks { for tag in t.tags { counts[tag, default: 0] += 1 } }
        let top = Double(counts.values.max() ?? 1)
        p.tagAffinity = counts.mapValues { Double($0) / top }
        p.artists = Set(likedTracks.map { $0.artist.lowercased() })
        return p
    }
}

/// Tâm trạng "mặc định" theo giờ trong ngày: đêm thì dịu và chậm, ban ngày thì sáng và nhiều năng lượng hơn
enum TimeOfDay {
    static func prior(hour: Int) -> VA {
        switch hour {
        case 21...23, 0...4: return VA(0.10, -0.60)
        case 18...20: return VA(0.20, -0.20)
        case 5...11: return VA(0.40, 0.20)
        default: return VA(0.40, 0.40)
        }
    }

    static func label(hour: Int) -> String {
        switch hour {
        case 21...23, 0...4: return "đêm khuya"
        case 18...20: return "buổi tối"
        case 5...11: return "buổi sáng"
        default: return "buổi chiều"
        }
    }
}

/// Gợi ý bài giống như YouTube "tiếp theo": gần tâm trạng mục tiêu, hợp gu, tránh lặp lại và tránh bài đã bỏ qua.
/// Chạy hoàn toàn trên máy, dựa trên nhãn V-A của từng bài (do AI phân tích khi dựng catalog) và hành vi nghe của người dùng.
struct Suggester {
    let catalog: Catalog

    func tracks(near target: VA, profile: TasteProfile, seed: Track? = nil, limit: Int = 15,
                excluding: Set<String> = [], maxPerArtist: Int = 2) -> [Track] {
        let recent = Set(profile.recent.suffix(20))
        let ranked = catalog.tracks
            .filter { !excluding.contains($0.id) && $0.id != seed?.id }
            .map { ($0, score($0, target: target, profile: profile, seed: seed, recent: recent)) }
            .sorted { $0.1 > $1.1 }
        var out: [Track] = []
        var perArtist: [String: Int] = [:]
        for (t, _) in ranked {
            let a = t.artist.lowercased()
            if perArtist[a, default: 0] >= maxPerArtist { continue }
            perArtist[a, default: 0] += 1
            out.append(t)
            if out.count == limit { break }
        }
        return out
    }

    private func score(_ t: Track, target: VA, profile: TasteProfile, seed: Track?, recent: Set<String>) -> Double {
        var s = -t.va.distance(to: target)
        if !profile.tagAffinity.isEmpty, !t.tags.isEmpty {
            s += 0.20 * (t.tags.map { profile.tagAffinity[$0] ?? 0 }.reduce(0, +) / Double(t.tags.count))
        }
        if profile.artists.contains(t.artist.lowercased()) { s += 0.08 }
        if let seed {
            s += 0.08 * Double(Set(seed.tags).intersection(t.tags).count)
            if seed.artist.lowercased() == t.artist.lowercased() { s += 0.10 }
        }
        if profile.skipped.contains(t.id) { s -= 0.6 }
        if profile.liked.contains(t.id) { s -= 0.4 }      // gợi ý bài mới, bài đã thích đã có ở tab Yêu thích
        if recent.contains(t.id) { s -= 0.3 }
        return s
    }
}
