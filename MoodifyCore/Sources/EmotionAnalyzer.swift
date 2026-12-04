import Foundation

struct VAEstimate { let va: VA; let confidence: Double }

enum VoiceEmotion: String, CaseIterable {
    case angry, disgusted, fearful, happy, neutral, other, sad, surprised, unknown

    var title: String {
        switch self {
        case .angry: "tức giận"
        case .disgusted: "khó chịu"
        case .fearful: "lo sợ"
        case .happy: "vui"
        case .neutral: "trung tính"
        case .other: "khác"
        case .sad: "buồn"
        case .surprised: "ngạc nhiên"
        case .unknown: "chưa rõ"
        }
    }

    var va: VA? {
        switch self {
        case .angry: VA(-0.65, 0.75)
        case .disgusted: VA(-0.55, 0.2)
        case .fearful: VA(-0.65, 0.5)
        case .happy: VA(0.7, 0.55)
        case .neutral: VA(0, 0)
        case .other, .unknown: nil
        case .sad: VA(-0.7, -0.45)
        case .surprised: VA(0.15, 0.65)
        }
    }
}

struct VoiceEmotionEstimate {
    let emotion: VoiceEmotion
    let confidence: Double
    var va: VA? { emotion.va }
}

enum VoiceEmotionClassifier {
    static func classify(probabilities: [Double]) -> VoiceEmotionEstimate? {
        guard probabilities.count == VoiceEmotion.allCases.count,
              probabilities.allSatisfy({ $0.isFinite && $0 >= 0 }),
              probabilities.reduce(0, +) > 0,
              let bestIndex = probabilities.indices.max(by: { probabilities[$0] < probabilities[$1] })
        else { return nil }

        return VoiceEmotionEstimate(
            emotion: VoiceEmotion.allCases[bestIndex],
            confidence: probabilities[bestIndex]
        )
    }
}

enum YouTubeMoodQuery {
    static func make(for va: VA, goal: Goal) -> String {
        switch goal {
        case .sleep:
            return "gentle mellow lofi chill soft piano relaxing sleep music"
        case .energize:
            return "uplifting feel good energetic pop music"
        case .accompany:
            if va.valence < -0.3, va.arousal > 0.3 {
                return "calming mellow lofi stress relief gentle instrumental"
            }
            if va.valence < -0.3 {
                return "soothing gentle mid-tempo lofi chill soft piano"
            }
            if va.arousal < -0.35 {
                return "soft ambient lofi mellow relaxing music"
            }
            if va.valence > 0.3, va.arousal > 0.3 {
                return "uplifting upbeat chill pop feel good music"
            }
            return "mellow mid-tempo lofi chill relaxing music"
        }
    }
}

/// Giao diện chung: sau này thay KeywordAnalyzer bằng model Core ML (regression, ví dụ PhoBERT nén)
/// mà không phải sửa phần còn lại của app.
protocol EmotionAnalyzing {
    func analyze(_ text: String) async -> VAEstimate
}

/// Bản dự phòng chạy được ở mọi máy, dùng khi chưa có model hoặc máy yếu.
struct KeywordAnalyzer: EmotionAnalyzing {
    private let rules: [(words: [String], dv: Double, da: Double)] = [
        (["vui", "tuyệt", "hạnh phúc", "yêu", "ổn"], 0.5, 0.1),
        (["buồn", "chán", "cô đơn", "thất vọng", "khóc"], -0.6, -0.3),
        (["mệt", "kiệt sức", "buồn ngủ", "uể oải"], -0.2, -0.6),
        (["căng", "stress", "áp lực", "lo ", "deadline"], -0.4, 0.5),
        (["hào hứng", "phấn khích", "náo nức"], 0.5, 0.6),
    ]

    func analyze(_ text: String) async -> VAEstimate {
        let t = text.lowercased()
        var v = 0.0, a = 0.0, hits = 0
        for r in rules where r.words.contains(where: t.contains) { v += r.dv; a += r.da; hits += 1 }
        let conf = hits == 0 ? 0.1 : min(0.6, 0.25 + 0.1 * Double(hits))   // luôn thấp: cần người dùng xác nhận
        return VAEstimate(va: VA(v, a).clamped, confidence: conf)
    }
}

/// Lưới an toàn bằng quy tắc cố định, chạy trước mọi bước khác và hoàn toàn cục bộ.
/// Chỉ là phát hiện thô: cần chuyên gia sức khỏe tâm thần rà soát danh sách và nội dung hỗ trợ trước khi phát hành.
struct CrisisDetector {
    private let phrases = ["tự tử", "muốn chết", "không muốn sống", "kết thúc cuộc đời", "tự làm đau", "tự hại",
                           "muon chet", "khong muon song"]
    func needsSupport(_ text: String) -> Bool {
        let t = text.lowercased()
        return phrases.contains(where: t.contains)
    }
}
