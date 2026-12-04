import Foundation

enum CatalogConfig {
    /// Địa chỉ file catalog.csv trên một máy chủ tĩnh (GitHub Pages, Cloudflare Pages, S3…) để cập nhật danh sách bài
    /// mà không cần phát hành lại app. Để nil nếu chưa dùng. Chỉ tải về một chiều (GET), không gửi dữ liệu người dùng.
    static let remoteURL: URL? = nil
}

/// Nạp danh mục bài hát: bản tải về từ máy chủ (nếu có) hoặc bản đóng gói trong app.
/// Catalog KHÔNG cần YouTube ID: bài nào chưa có ID thì app tự tìm trên YouTube lúc phát (YouTubeSearchService).
/// Video từng báo lỗi được ghi nhớ trong YouTubeSearchCache, không còn nằm ở đây.
enum CatalogStore {
    private static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("catalog.csv")
    }

    static func load() -> Catalog {
        if let text = try? String(contentsOf: cacheURL, encoding: .utf8) {
            let tracks = Catalog.parse(csv: text)
            if !tracks.isEmpty { return Catalog(tracks: tracks) }
        }
        return (try? Catalog()) ?? Catalog(tracks: [])
    }

    /// Tải catalog mới. Trả về true nếu đã lưu được bản mới.
    static func refreshFromServer() async -> Bool {
        guard let url = CatalogConfig.remoteURL else { return false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8),
              !Catalog.parse(csv: text).isEmpty else { return false }
        return (try? data.write(to: cacheURL, options: .atomic)) != nil
    }
}
