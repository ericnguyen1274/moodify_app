import Foundation

/// Bộ nhớ đệm trên máy: kết quả tìm kiếm, video người dùng đã chọn, video từng báo lỗi.
/// Mở lại một bài đã nghe thì không gọi API nữa.
final class YouTubeSearchCache {
    struct Entry: Codable, Equatable {
        var query: String
        var videos: [YouTubeVideo]
        var savedAt: Date
    }

    private struct Store: Codable {
        var entries: [String: Entry] = [:]
        var chosen: [String: String] = [:]
        var bad: [String: Date] = [:]
        var noResults: [String: Date] = [:]
    }

    static let shared = YouTubeSearchCache()

    static var defaultURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("youtube-cache.json")
    }

    private let url: URL?
    private let ttl: TimeInterval
    private let badTTL: TimeInterval
    private let noResultsTTL: TimeInterval
    private let now: () -> Date
    private let lock = NSLock()
    private var store = Store()

    /// `fileURL = nil` thì chỉ giữ trong bộ nhớ (dùng cho test)
    init(fileURL: URL? = YouTubeSearchCache.defaultURL, ttl: TimeInterval = 7 * 86_400,
         badTTL: TimeInterval = 30 * 86_400, noResultsTTL: TimeInterval = 86_400,
         now: @escaping () -> Date = Date.init) {
        self.url = fileURL; self.ttl = ttl; self.badTTL = badTTL; self.noResultsTTL = noResultsTTL; self.now = now
        if let fileURL, let data = try? Data(contentsOf: fileURL) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            if let s = try? dec.decode(Store.self, from: data) { store = s }
        }
    }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    private func persist() {
        guard let url else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(store) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: Kết quả tìm kiếm
    func entry(for key: String, allowStale: Bool = false) -> Entry? {
        locked { () -> Entry? in
            guard let e = store.entries[key] else { return nil }
            return (allowStale || now().timeIntervalSince(e.savedAt) < ttl) ? e : nil
        }
    }

    func save(key: String, query: String, videos: [YouTubeVideo]) {
        locked {
            store.entries[key] = Entry(query: query, videos: videos, savedAt: now())
            store.noResults[key] = nil
            persist()
        }
    }

    func video(videoID: String) -> YouTubeVideo? {
        locked {
            store.entries.values.lazy
                .flatMap(\.videos)
                .first { $0.videoID == videoID }
        }
    }

    func markNoResults(_ key: String) { locked { store.noResults[key] = now(); persist() } }

    func hasRecentNoResults(_ key: String) -> Bool {
        locked { store.noResults[key].map { now().timeIntervalSince($0) < noResultsTTL } ?? false }
    }

    // MARK: Video người dùng đã chọn hoặc đã phát thành công
    func chosenVideoID(for key: String) -> String? { locked { store.chosen[key] } }
    func rememberChosen(_ videoID: String, for key: String) { locked { store.chosen[key] = videoID; persist() } }
    func clearChosen(for key: String) { locked { store.chosen[key] = nil; persist() } }

    // MARK: Video từng báo lỗi (hết hạn sau 30 ngày vì video có thể được mở lại)
    func markBad(_ videoID: String) { locked { store.bad[videoID] = now(); persist() } }

    func isBad(_ videoID: String) -> Bool {
        locked { store.bad[videoID].map { now().timeIntervalSince($0) < badTTL } ?? false }
    }

    var badIDs: Set<String> {
        locked { Set(store.bad.filter { now().timeIntervalSince($0.value) < badTTL }.keys) }
    }

    func clear() { locked { store = Store(); persist() } }
}
