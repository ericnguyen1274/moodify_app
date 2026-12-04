import Foundation
import SwiftData

// MARK: - Không gian cảm xúc (Russell circumplex): mỗi trục từ -1 đến 1
struct VA: Codable, Equatable, Hashable {
    var valence: Double   // nặng lòng ↔ nhẹ lòng
    var arousal: Double   // năng lượng thấp ↔ cao
    init(_ valence: Double, _ arousal: Double) { self.valence = valence; self.arousal = arousal }

    func distance(to o: VA) -> Double { hypot(valence - o.valence, arousal - o.arousal) }
    func lerp(to o: VA, t: Double) -> VA { VA(valence + (o.valence - valence) * t, arousal + (o.arousal - arousal) * t) }
    /// Giữ điểm trong hình tròn đơn vị (khớp với quả cầu trên UI)
    var clamped: VA { let m = hypot(valence, arousal); return m > 1 ? VA(valence / m, arousal / m) : self }
}

enum Mode: String, Codable { case selfPick, emotionAI }

enum Goal: String, Codable, CaseIterable {
    case sleep, energize, accompany
    func target(from start: VA) -> VA {
        switch self {
        case .sleep:     return VA(0.2, -0.85)
        case .energize:  return VA(0.65, 0.55)
        case .accompany: return start
        }
    }
}

// MARK: - Catalog (file JSON đóng gói trong app, chỉ đọc)
struct Track: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let youtubeID: String?
    let valence: Double
    let arousal: Double
    var tags: [String] = []      // ví dụ: vpop, rap, us, uk, europe, asia, cn, piano
    var year: Int? = nil         // dùng để xếp "mới nhất"
    var lastSearchDate: String? = nil   // ngày pipeline tìm YouTube lần cuối (yyyy-MM-dd), có thể trống
    var va: VA { VA(valence, arousal) }
}

// MARK: - Dữ liệu người dùng (SwiftData, lưu cục bộ, cần iOS 17+)
@Model final class Session {
    @Attribute(.unique) var id: UUID
    var date: Date
    var timeSlot: String
    var modeRaw: String
    var goalRaw: String?
    var startValence: Double
    var startArousal: Double
    var confidence: Double
    var userAdjusted: Bool
    var rating: Int?          // 1 = hợp, -1 = không hợp
    var note: String
    @Relationship(deleteRule: .cascade) var items: [SessionItem] = []

    var start: VA { VA(startValence, startArousal) }
    var mode: Mode { Mode(rawValue: modeRaw) ?? .selfPick }
    var goal: Goal? { goalRaw.flatMap(Goal.init(rawValue:)) }

    init(id: UUID = UUID(), date: Date, timeSlot: String, mode: Mode, goal: Goal?, start: VA,
         confidence: Double, userAdjusted: Bool, rating: Int?, note: String) {
        self.id = id; self.date = date; self.timeSlot = timeSlot
        self.modeRaw = mode.rawValue; self.goalRaw = goal?.rawValue
        self.startValence = start.valence; self.startArousal = start.arousal
        self.confidence = confidence; self.userAdjusted = userAdjusted
        self.rating = rating; self.note = note
    }
}

@Model final class SessionItem {
    var trackID: String
    var order: Int
    var liked: Bool
    var skipped: Bool
    init(trackID: String, order: Int, liked: Bool, skipped: Bool) {
        self.trackID = trackID; self.order = order; self.liked = liked; self.skipped = skipped
    }
}

/// Danh sách "đã thích" chung, độc lập với từng buổi nghe
@Model final class LikedTrack {
    @Attribute(.unique) var trackID: String
    var likedAt: Date
    init(trackID: String, likedAt: Date = Date()) { self.trackID = trackID; self.likedAt = likedAt }
}
