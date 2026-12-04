import Foundation

/// Chọn bài hoàn toàn trên máy: đi từ tâm trạng hiện tại đến đích theo một quỹ đạo trong không gian V-A.
struct Recommender {
    let catalog: Catalog

    struct Feedback {
        var liked: Set<String> = []     // bài từng thích: được ưu tiên nhẹ
        var skipped: Set<String> = []   // bài hay bỏ qua: bị trừ điểm
    }

    func plan(from start: VA, goal: Goal, count: Int = 8,
              excluding: Set<String> = [], feedback: Feedback = .init()) -> [Track] {
        plan(from: start, to: goal.target(from: start), count: count, excluding: excluding, feedback: feedback)
    }

    func plan(from start: VA, to target: VA, count: Int = 8,
              excluding: Set<String> = [], feedback: Feedback = .init()) -> [Track] {
        guard count > 0 else { return [] }
        var used = excluding
        var result: [Track] = []
        for i in 0..<count {
            let t = count > 1 ? Double(i) / Double(count - 1) : 0
            let p = start.lerp(to: target, t: t)
            let best = catalog.tracks
                .filter { !used.contains($0.id) }
                .min { score($0, p, feedback) < score($1, p, feedback) }
            guard let pick = best else { break }
            used.insert(pick.id)
            result.append(pick)
        }
        return result
    }

    /// Càng nhỏ càng hợp
    private func score(_ track: Track, _ point: VA, _ fb: Feedback) -> Double {
        var s = track.va.distance(to: point)
        if fb.liked.contains(track.id) { s -= 0.08 }
        if fb.skipped.contains(track.id) { s += 0.25 }
        return s
    }
}
