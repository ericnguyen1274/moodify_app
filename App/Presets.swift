import SwiftUI

/// Playlist có sẵn trong "không gian riêng tư". Lọc theo nhãn (tags) trong catalog.csv, xếp mới nhất trước.
struct Preset: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let va: VA                       // chỉ dùng để chọn màu thẻ
    let anyTags: Set<String>         // bài có ít nhất một nhãn trong tập này
    var alsoAnyOf: Set<String>? = nil // và (nếu có) ít nhất một nhãn trong tập này, ví dụ rap thì phải là us hoặc uk
    let limit: Int

    func tracks(in catalog: Catalog) -> [Track] {
        catalog.tracks
            .filter { t in
                let tg = Set(t.tags)
                guard !tg.isDisjoint(with: anyTags) else { return false }
                if let also = alsoAnyOf { return !tg.isDisjoint(with: also) }
                return true
            }
            .sorted { a, b in
                let ya = a.year ?? 0, yb = b.year ?? 0
                return ya != yb ? ya > yb : a.title < b.title
            }
            .prefix(limit)
            .map { $0 }
    }

    static let all: [Preset] = [
        Preset(id: "vpop", title: "V-pop mới nhất", subtitle: "50 bài mới nhất", icon: "music.mic",
               va: VA(0.3, 0.2), anyTags: ["vpop"], limit: 50),
        Preset(id: "rap", title: "Rap Âu Mỹ", subtitle: "Rap US–UK", icon: "bolt.fill",
               va: VA(-0.1, 0.85), anyTags: ["rap"], alsoAnyOf: ["us", "uk"], limit: 50),
        Preset(id: "europe", title: "Nhạc châu Âu", subtitle: "Pop, rock, indie châu Âu", icon: "globe.europe.africa.fill",
               va: VA(0.4, 0.1), anyTags: ["europe", "uk"], limit: 50),
        Preset(id: "asia", title: "Nhạc châu Á", subtitle: "K-pop, J-pop và hơn nữa", icon: "globe.asia.australia.fill",
               va: VA(0.6, 0.5), anyTags: ["asia", "kpop", "jpop"], limit: 50),
        Preset(id: "piano", title: "Piano nhẹ nhàng", subtitle: "Êm dịu để thư giãn", icon: "pianokeys",
               va: VA(0.25, -0.75), anyTags: ["piano"], limit: 50),
        Preset(id: "cn", title: "Nhạc Trung Hoa", subtitle: "Từ cổ điển đến hiện đại", icon: "leaf.fill",
               va: VA(0.3, -0.3), anyTags: ["cn"], limit: 50),
    ]
}
