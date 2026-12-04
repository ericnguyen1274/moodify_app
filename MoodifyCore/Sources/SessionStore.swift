import Foundation
import SwiftData

struct SessionDraft {
    var date = Date()
    var timeSlot: String
    var mode: Mode
    var goal: Goal?
    var start: VA
    var confidence: Double = 1
    var userAdjusted = false
    var trackIDs: [String]
    var liked: Set<String> = []
    var skipped: Set<String> = []
    var rating: Int?
    var note = ""
}

struct DayPoint { let day: Date; let va: VA }

/// Toàn bộ lịch sử và danh sách "đã thích" nằm trong SwiftData trên máy. Không có mạng.
final class SessionStore {
    let context: ModelContext
    init(context: ModelContext) { self.context = context }

    // MARK: Lưu buổi nghe
    @discardableResult
    func save(_ d: SessionDraft) throws -> Session {
        let s = Session(date: d.date, timeSlot: d.timeSlot, mode: d.mode, goal: d.goal, start: d.start,
                        confidence: d.confidence, userAdjusted: d.userAdjusted, rating: d.rating, note: d.note)
        s.items = d.trackIDs.enumerated().map { i, id in
            SessionItem(trackID: id, order: i, liked: d.liked.contains(id), skipped: d.skipped.contains(id))
        }
        context.insert(s)
        for id in d.liked { try setLiked(id, true, saving: false) }
        try context.save()
        return s
    }

    // MARK: Nút "đã thích"
    /// Trả về trạng thái mới (true = đã thích)
    @discardableResult
    func toggleLike(_ trackID: String) throws -> Bool {
        let now = !(try likedIDs().contains(trackID))
        try setLiked(trackID, now, saving: true)
        return now
    }

    func likedIDs() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<LikedTrack>()).map(\.trackID))
    }

    private func setLiked(_ id: String, _ liked: Bool, saving: Bool) throws {
        let found = try context.fetch(FetchDescriptor<LikedTrack>(predicate: #Predicate { $0.trackID == id }))
        if liked, found.isEmpty { context.insert(LikedTrack(trackID: id)) }
        if !liked { for f in found { context.delete(f) } }
        if saving { try context.save() }
    }

    // MARK: Truy vấn lịch sử
    func sessions(limit: Int = 60) throws -> [Session] {
        var f = FetchDescriptor<Session>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        f.fetchLimit = limit
        return try context.fetch(f)
    }

    /// Dữ liệu cho biểu đồ xu hướng: trung bình V-A theo từng ngày
    func trend(days: Int = 14, calendar: Calendar = .current) throws -> [DayPoint] {
        let since = calendar.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let rows = try context.fetch(FetchDescriptor<Session>(predicate: #Predicate { $0.date >= since }))
        return Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
            .map { day, list in
                let v = list.map(\.startValence).reduce(0, +) / Double(list.count)
                let a = list.map(\.startArousal).reduce(0, +) / Double(list.count)
                return DayPoint(day: day, va: VA(v, a))
            }
            .sorted { $0.day < $1.day }
    }

    /// "Tối nay giống ngày 14/11": tìm buổi cũ có tâm trạng gần nhất và không bị đánh giá "không hợp"
    func similarPastSession(to va: VA, within radius: Double = 0.25, calendar: Calendar = .current) throws -> Session? {
        try sessions(limit: 90)
            .filter { !calendar.isDateInToday($0.date) && $0.rating != -1 && $0.start.distance(to: va) <= radius }
            .min { $0.start.distance(to: va) < $1.start.distance(to: va) }
    }

    /// Dữ liệu cá nhân hóa cho Recommender
    func feedback() throws -> Recommender.Feedback {
        let items = try context.fetch(FetchDescriptor<SessionItem>())
        return .init(liked: try likedIDs(), skipped: Set(items.filter(\.skipped).map(\.trackID)))
    }

    // MARK: Xóa
    func delete(_ s: Session) throws { context.delete(s); try context.save() }
    func deleteEverything() throws {
        try context.delete(model: Session.self)
        try context.delete(model: LikedTrack.self)
        try context.save()
    }
}

// MARK: - Xuất/nhập (dùng cho sao lưu mã hóa)
struct ItemDTO: Codable { let trackID: String; let order: Int; let liked: Bool; let skipped: Bool }
struct SessionDTO: Codable {
    let id: UUID; let date: Date; let timeSlot: String; let mode: String; let goal: String?
    let valence: Double; let arousal: Double; let confidence: Double; let userAdjusted: Bool
    let rating: Int?; let note: String; let items: [ItemDTO]
}
struct BackupPayload: Codable { var version = 1; var sessions: [SessionDTO]; var liked: [String] }

extension SessionStore {
    func exportPayload() throws -> BackupPayload {
        let all = try context.fetch(FetchDescriptor<Session>(sortBy: [SortDescriptor(\.date)]))
        let dtos = all.map { s in
            SessionDTO(id: s.id, date: s.date, timeSlot: s.timeSlot, mode: s.modeRaw, goal: s.goalRaw,
                       valence: s.startValence, arousal: s.startArousal, confidence: s.confidence,
                       userAdjusted: s.userAdjusted, rating: s.rating, note: s.note,
                       items: s.items.sorted { $0.order < $1.order }
                           .map { ItemDTO(trackID: $0.trackID, order: $0.order, liked: $0.liked, skipped: $0.skipped) })
        }
        return BackupPayload(sessions: dtos, liked: Array(try likedIDs()))
    }

    /// Gộp vào dữ liệu hiện có, bỏ qua buổi đã tồn tại. Trả về số buổi mới thêm.
    @discardableResult
    func importPayload(_ p: BackupPayload) throws -> Int {
        let existing = Set(try context.fetch(FetchDescriptor<Session>()).map(\.id))
        var added = 0
        for d in p.sessions where !existing.contains(d.id) {
            let s = Session(id: d.id, date: d.date, timeSlot: d.timeSlot, mode: Mode(rawValue: d.mode) ?? .selfPick,
                            goal: d.goal.flatMap(Goal.init(rawValue:)), start: VA(d.valence, d.arousal),
                            confidence: d.confidence, userAdjusted: d.userAdjusted, rating: d.rating, note: d.note)
            s.items = d.items.map { SessionItem(trackID: $0.trackID, order: $0.order, liked: $0.liked, skipped: $0.skipped) }
            context.insert(s); added += 1
        }
        for id in p.liked { try setLiked(id, true, saving: false) }
        try context.save()
        return added
    }
}
