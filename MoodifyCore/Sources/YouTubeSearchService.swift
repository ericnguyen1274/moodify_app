import Foundation

protocol HTTPClient {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

struct URLSessionClient: HTTPClient {
    var session: URLSession = .shared
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

/// Tự động tìm video YouTube cho một bài hát. Người dùng không phải nhập Video ID.
///
/// Thứ tự ưu tiên (tiết kiệm hạn mức, mở lại bài đã nghe thì không gọi API):
///   1. Video người dùng đã chọn hoặc đã phát thành công trước đó (cache)
///   2. YouTube ID có sẵn trong catalog (nếu có và chưa từng báo lỗi)
///   3. Kết quả tìm kiếm đã cache (còn hạn)
///   4. Gọi máy chủ trung gian (hoặc YouTube Data API ở bản DEBUG), chấm điểm rồi cache
final class YouTubeSearchService {
    let config: YouTubeAPIConfiguration
    let cache: YouTubeSearchCache
    private let http: HTTPClient
    private let defaults: UserDefaults
    private let now: () -> Date

    private enum Keys {
        static let day = "yt.quota.day"
        static let count = "yt.quota.count"
        static let blockedUntil = "yt.quota.blockedUntil"
    }

    init(config: YouTubeAPIConfiguration, cache: YouTubeSearchCache = .shared, http: HTTPClient = URLSessionClient(),
         defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.config = config; self.cache = cache; self.http = http; self.defaults = defaults; self.now = now
    }

    var isConfigured: Bool { config.transport != .unconfigured }

    /// Từ khóa tìm kiếm: "Tên bài + Nghệ sĩ + Official Audio"
    static func query(for track: Track) -> String { "\(track.title) \(track.artist) Official Audio" }

    // MARK: Chọn video để phát
    func resolve(for track: Track) async throws -> SearchOutcome {
        if let id = cache.chosenVideoID(for: track.id), !cache.isBad(id) {
            return SearchOutcome(ranked: [pinned(id, track: track, reason: "Bạn đã nghe video này trước đó")], fromCache: true)
        }
        if let id = track.youtubeID, !id.isEmpty, !cache.isBad(id) {
            return SearchOutcome(ranked: [pinned(id, track: track, reason: "Có sẵn trong catalog")], fromCache: true)
        }
        let r = try await searchDetailed(track: track, forceRefresh: false)
        return SearchOutcome(ranked: r.ranked, fromCache: r.fromCache)
    }

    /// Danh sách kết quả để người dùng chọn video khác
    func search(track: Track, forceRefresh: Bool = false) async throws -> [RankedVideo] {
        try await searchDetailed(track: track, forceRefresh: forceRefresh).ranked
    }

    /// Tìm video từ từ khóa do người dùng nhập, không cần có Track trong catalog.
    func search(query: String, forceRefresh: Bool = false) async throws -> [YouTubeVideo] {
        let normalized = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !normalized.isEmpty, normalized.count <= 120 else { throw YouTubeSearchError.invalidQuery }

        let key = "youtube-query:\(SearchText.fold(normalized))"
        if !forceRefresh {
            if let entry = cache.entry(for: key) {
                let available = availableVideos(entry.videos)
                if available.isEmpty { throw YouTubeSearchError.noResults }
                return available
            }
            if cache.hasRecentNoResults(key) { throw YouTubeSearchError.noResults }
        }

        let videos = try await fetch(query: normalized)
        cache.save(key: key, query: normalized, videos: videos)
        let available = availableVideos(videos)
        if available.isEmpty {
            cache.markNoResults(key)
            throw YouTubeSearchError.noResults
        }
        return available
    }

    private func availableVideos(_ videos: [YouTubeVideo]) -> [YouTubeVideo] {
        var seen = Set<String>()
        return videos.filter { video in
            video.videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
                && video.embeddable
                && video.isPublic
                && video.isAvailable(in: config.regionCode)
                && !cache.isBad(video.videoID)
                && seen.insert(video.videoID).inserted
        }
    }

    private func pinned(_ id: String, track: Track, reason: String) -> RankedVideo {
        let known = cache.entry(for: track.id, allowStale: true)?.videos.first { $0.videoID == id }
        let video = known ?? YouTubeVideo(videoID: id, title: track.title, channelTitle: track.artist)
        return RankedVideo(video: video, score: 100, reasons: [reason], isBad: false, titleMatch: 1)
    }

    private func searchDetailed(track: Track, forceRefresh: Bool) async throws -> (ranked: [RankedVideo], fromCache: Bool) {
        let key = track.id
        if !forceRefresh {
            if let e = cache.entry(for: key) {
                let r = YouTubeRanker.rank(e.videos, for: track, bad: cache.badIDs, region: config.regionCode)
                if r.isEmpty { throw YouTubeSearchError.noResults }
                return (r, true)
            }
            if cache.hasRecentNoResults(key) { throw YouTubeSearchError.noResults }
        }
        let q = Self.query(for: track)
        let videos = try await fetch(query: q)
        cache.save(key: key, query: q, videos: videos)
        let ranked = YouTubeRanker.rank(videos, for: track, bad: cache.badIDs, region: config.regionCode)
        if ranked.isEmpty { cache.markNoResults(key); throw YouTubeSearchError.noResults }
        return (ranked, false)
    }

    // MARK: Gọi mạng
    private func fetch(query: String) async throws -> [YouTubeVideo] {
        switch config.transport {
        case .unconfigured:
            throw YouTubeSearchError.notConfigured
        case .proxy(let base, let token):
            try consumeQuota()
            return try await fetchViaProxy(base: base, token: token, query: query)
        case .direct(let key):
            try consumeQuota()
            return try await fetchDirect(apiKey: key, query: query)
        }
    }

    private func consumeQuota() throws {
        if let until = defaults.object(forKey: Keys.blockedUntil) as? Date, until > now() {
            throw YouTubeSearchError.quotaExceeded
        }
        let today = Int(now().timeIntervalSince1970 / 86_400)
        var count = defaults.integer(forKey: Keys.count)
        if defaults.integer(forKey: Keys.day) != today { count = 0; defaults.set(today, forKey: Keys.day) }
        guard count < config.dailySearchLimit else { throw YouTubeSearchError.quotaExceeded }
        defaults.set(count + 1, forKey: Keys.count)
    }

    private func blockQuota() {
        defaults.set(now().addingTimeInterval(config.quotaCooldown), forKey: Keys.blockedUntil)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await http.data(for: request)
            guard let r = response as? HTTPURLResponse else { throw YouTubeSearchError.invalidResponse }
            switch r.statusCode {
            case 200..<300:
                return data
            case 429:
                blockQuota(); throw YouTubeSearchError.quotaExceeded
            case 403 where Self.isQuotaBody(data):
                blockQuota(); throw YouTubeSearchError.quotaExceeded
            default:
                throw YouTubeSearchError.http(r.statusCode)
            }
        } catch let e as YouTubeSearchError {
            throw e
        } catch {
            throw YouTubeSearchError.offline
        }
    }

    private static func isQuotaBody(_ data: Data) -> Bool {
        guard let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("quotaExceeded") || s.contains("dailyLimitExceeded") || s.contains("rateLimitExceeded")
    }

    // MARK: Máy chủ trung gian (Cloudflare Worker): trả về danh sách video đã chuẩn hóa
    private func fetchViaProxy(base: URL, token: String?, query: String) async throws -> [YouTubeVideo] {
        guard var comps = URLComponents(url: base.appendingPathComponent("search"), resolvingAgainstBaseURL: false) else {
            throw YouTubeSearchError.invalidResponse
        }
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "region", value: config.regionCode),
            URLQueryItem(name: "max", value: String(config.maxResults)),
        ]
        guard let url = comps.url else { throw YouTubeSearchError.invalidResponse }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "GET"
        if let token { req.setValue(token, forHTTPHeaderField: "x-moodify-token") }
        let data = try await send(req)
        struct Body: Decodable { let items: [YouTubeVideo] }
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else { throw YouTubeSearchError.invalidResponse }
        return body.items
    }

    // MARK: Gọi thẳng YouTube Data API (chỉ bản DEBUG, khóa nằm trên máy lập trình viên)
    private struct SearchList: Decodable {
        struct Item: Decodable { struct ID: Decodable { let videoId: String? }; let id: ID }
        let items: [Item]
    }

    private struct VideoList: Decodable {
        struct Item: Decodable {
            struct Snippet: Decodable { let title: String; let channelTitle: String; let publishedAt: String? }
            struct Restriction: Decodable { let blocked: [String]?; let allowed: [String]? }
            struct Details: Decodable { let duration: String?; let regionRestriction: Restriction? }
            struct Status: Decodable { let embeddable: Bool?; let privacyStatus: String? }
            let id: String
            let snippet: Snippet
            let contentDetails: Details?
            let status: Status?
        }
        let items: [Item]
    }

    private func fetchDirect(apiKey: String, query: String) async throws -> [YouTubeVideo] {
        var s = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        s.queryItems = [
            URLQueryItem(name: "part", value: "snippet"), URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoCategoryId", value: "10"), URLQueryItem(name: "videoEmbeddable", value: "true"),
            URLQueryItem(name: "maxResults", value: String(config.maxResults)),
            URLQueryItem(name: "regionCode", value: config.regionCode),
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "key", value: apiKey),
        ]
        let searchData = try await send(URLRequest(url: s.url!, timeoutInterval: 15))
        guard let found = try? JSONDecoder().decode(SearchList.self, from: searchData) else { throw YouTubeSearchError.invalidResponse }
        let ids = found.items.compactMap { $0.id.videoId }
        if ids.isEmpty { return [] }

        var v = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")!
        v.queryItems = [
            URLQueryItem(name: "part", value: "snippet,contentDetails,status"),
            URLQueryItem(name: "id", value: ids.joined(separator: ",")), URLQueryItem(name: "key", value: apiKey),
        ]
        let videoData = try await send(URLRequest(url: v.url!, timeoutInterval: 15))
        guard let list = try? JSONDecoder().decode(VideoList.self, from: videoData) else { throw YouTubeSearchError.invalidResponse }
        let byID = Dictionary(list.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { id in
            guard let it = byID[id] else { return nil }
            return YouTubeVideo(
                videoID: id, title: it.snippet.title, channelTitle: it.snippet.channelTitle, publishedAt: it.snippet.publishedAt,
                embeddable: it.status?.embeddable ?? false,
                isPublic: (it.status?.privacyStatus ?? "public") == "public",
                durationSeconds: it.contentDetails?.duration.flatMap(Self.parseDuration),
                blockedRegions: it.contentDetails?.regionRestriction?.blocked ?? [],
                allowedRegions: it.contentDetails?.regionRestriction?.allowed)
        }
    }

    /// "PT1H2M3S" -> giây
    static func parseDuration(_ iso: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: "^PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?$"),
              let m = re.firstMatch(in: iso, range: NSRange(iso.startIndex..., in: iso)) else { return nil }
        func part(_ i: Int) -> Int {
            guard let r = Range(m.range(at: i), in: iso) else { return 0 }
            return Int(iso[r]) ?? 0
        }
        return part(1) * 3600 + part(2) * 60 + part(3)
    }
}
