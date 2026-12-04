import Foundation

extension VAEstimate {
    /// Dưới ngưỡng này, UI phải hỏi lại người dùng thay vì tự kết luận.
    var needsConfirmation: Bool { confidence < 0.7 }
}

/// Câu mô tả luôn ở dạng giả định ("đúng không?"), không kết luận chắc chắn.
enum VADescriber {
    static func sentence(for va: VA, confidence: Double) -> String {
        if confidence < 0.3 {
            return "Mình chưa chắc lắm về hôm nay của bạn. Bạn chọn giúp mình một biểu tượng nhé."
        }
        let energy = va.arousal < -0.25 ? "trầm" : (va.arousal > 0.25 ? "nhiều năng lượng" : "bình lặng")
        let mood = va.valence < -0.25 ? "hơi nặng lòng" : (va.valence > 0.25 ? "nhẹ lòng" : "trung tính")
        return "Hôm nay mình thấy bạn khá \(energy) và \(mood), đúng không?"
    }

    /// Chọn nhanh bằng biểu tượng, một chạm là đặt lại điểm V-A
    static let quickPicks: [(emoji: String, va: VA)] = [
        ("😢", VA(-0.7, -0.5)), ("😠", VA(-0.6, 0.6)), ("😴", VA(-0.1, -0.85)),
        ("😐", VA(0, 0)), ("🙂", VA(0.5, -0.1)), ("🤩", VA(0.7, 0.7)),
    ]
}
