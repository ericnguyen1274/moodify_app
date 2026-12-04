import Foundation

/// Một video YouTube đã chuẩn hóa (từ máy chủ trung gian hoặc từ YouTube Data API).
/// Các trường không chắc chắn được hiểu theo hướng thận trọng: thiếu thông tin nhúng thì coi là KHÔNG nhúng được.
struct YouTubeVideo: Codable, Hashable, Identifiable {
    let videoID: String
    let title: String
    let channelTitle: String
    var publishedAt: String?
    var embeddable: Bool
    var isPublic: Bool
    var durationSeconds: Int?
    var blockedRegions: [String]
    var allowedRegions: [String]?

    var id: String { videoID }
    var thumbnailURL: URL? { URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg") }

    init(videoID: String, title: String, channelTitle: String, publishedAt: String? = nil,
         embeddable: Bool = true, isPublic: Bool = true, durationSeconds: Int? = nil,
         blockedRegions: [String] = [], allowedRegions: [String]? = nil) {
        self.videoID = videoID; self.title = title; self.channelTitle = channelTitle
        self.publishedAt = publishedAt; self.embeddable = embeddable; self.isPublic = isPublic
        self.durationSeconds = durationSeconds; self.blockedRegions = blockedRegions; self.allowedRegions = allowedRegions
    }

    private enum CodingKeys: String, CodingKey {
        case videoID, title, channelTitle, publishedAt, embeddable, isPublic, durationSeconds, blockedRegions, allowedRegions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        videoID = try c.decode(String.self, forKey: .videoID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        channelTitle = try c.decodeIfPresent(String.self, forKey: .channelTitle) ?? ""
        publishedAt = try c.decodeIfPresent(String.self, forKey: .publishedAt)
        embeddable = try c.decodeIfPresent(Bool.self, forKey: .embeddable) ?? false   // không có thông tin = không giả định là nhúng được
        isPublic = try c.decodeIfPresent(Bool.self, forKey: .isPublic) ?? true
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        blockedRegions = try c.decodeIfPresent([String].self, forKey: .blockedRegions) ?? []
        allowedRegions = try c.decodeIfPresent([String].self, forKey: .allowedRegions)
    }

    func isAvailable(in region: String) -> Bool {
        if blockedRegions.contains(region) { return false }
        if let allowed = allowedRegions, !allowed.contains(region) { return false }
        return true
    }
}

/// Kết quả đã chấm điểm kèm lý do (hiển thị cho người dùng, không khẳng định "chính thức")
struct RankedVideo: Hashable, Identifiable {
    let video: YouTubeVideo
    let score: Double
    let reasons: [String]
    let isBad: Bool          // từng báo lỗi khi phát
    let titleMatch: Double   // 0...1: bao nhiêu từ trong tên bài xuất hiện trong tiêu đề video
    var id: String { video.videoID }
}

struct SearchOutcome {
    let ranked: [RankedVideo]
    let fromCache: Bool

    /// Video được chọn tự động: đủ giống tên bài và chưa từng báo lỗi.
    /// nil nghĩa là chưa đủ chắc, cần người dùng chọn trong danh sách.
    var best: RankedVideo? {
        ranked.first { !$0.isBad && $0.titleMatch >= YouTubeRanker.minTitleMatch }
    }
}

enum YouTubeSearchError: Error, Equatable {
    case notConfigured
    case offline
    case quotaExceeded
    case invalidQuery
    case invalidResponse
    case noResults
    case http(Int)
}

/// Lỗi phát nhạc ở dạng thân thiện với người dùng
struct PlaybackProblem: Equatable {
    enum Kind: Equatable {
        case unavailable, privateOrDeleted, embeddingDisabled, playbackError
        case network, quotaExceeded, invalidQuery, invalidResponse, notConfigured, noResults, playerConfiguration
    }
    let kind: Kind

    var message: String {
        switch kind {
        case .unavailable: return "Video này hiện không xem được."
        case .privateOrDeleted: return "Video đã bị xóa hoặc chuyển sang riêng tư."
        case .embeddingDisabled: return "Chủ sở hữu video không cho phát trong ứng dụng khác."
        case .playbackError: return "Trình phát gặp lỗi khi phát video này."
        case .network: return "Không có kết nối mạng. Kiểm tra mạng rồi thử lại nhé."
        case .quotaExceeded: return "Moodify đã dùng hết lượt tìm kiếm YouTube lúc này. Bạn thử lại sau, hoặc nghe lại một bài đã nghe trước đó."
        case .invalidQuery: return "Từ khóa tìm kiếm không hợp lệ hoặc quá dài."
        case .invalidResponse: return "YouTube trả về dữ liệu mà Moodify không đọc được. Bạn thử lại sau nhé."
        case .notConfigured: return "Ứng dụng chưa được cấu hình dịch vụ tìm kiếm YouTube."
        case .noResults: return "Không tìm thấy video phù hợp cho bài này."
        case .playerConfiguration: return "YouTube từ chối nguồn phát (lỗi cấu hình trình phát). Đây là lỗi của ứng dụng, không phải của video."
        }
    }

    /// Có nên đánh dấu video là lỗi hay không (lỗi cấu hình hoặc mạng thì không phải lỗi của video)
    var blamesVideo: Bool {
        switch kind {
        case .unavailable, .privateOrDeleted, .embeddingDisabled, .playbackError: return true
        default: return false
        }
    }

    static func from(_ error: YouTubeSearchError) -> PlaybackProblem {
        switch error {
        case .notConfigured: return .init(kind: .notConfigured)
        case .offline: return .init(kind: .network)
        case .quotaExceeded: return .init(kind: .quotaExceeded)
        case .invalidQuery: return .init(kind: .invalidQuery)
        case .invalidResponse, .http: return .init(kind: .invalidResponse)
        case .noResults: return .init(kind: .noResults)
        }
    }

    /// Mã lỗi của YouTube IFrame Player API
    static func fromPlayer(code: Int) -> PlaybackProblem {
        switch code {
        case 2: return .init(kind: .unavailable)
        case 100: return .init(kind: .privateOrDeleted)
        case 101, 150: return .init(kind: .embeddingDisabled)
        case 152, 153: return .init(kind: .playerConfiguration)
        default: return .init(kind: .playbackError)
        }
    }
}
