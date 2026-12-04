import Foundation

/// Cấu hình dịch vụ tìm kiếm, tách riêng khỏi logic tìm kiếm. KHÔNG chứa khóa API trong mã nguồn:
/// giá trị được nạp từ Info.plist, do các file .xcconfig (không đưa lên Git) điền vào lúc build.
struct YouTubeAPIConfiguration {
    enum Transport: Equatable {
        /// Khuyến nghị: gọi qua máy chủ trung gian (Cloudflare Worker), khóa API nằm trên máy chủ
        case proxy(baseURL: URL, token: String?)
        /// Chỉ dành cho bản DEBUG khi phát triển: gọi thẳng YouTube Data API bằng khóa của riêng bạn
        case direct(apiKey: String)
        case unconfigured
    }

    var transport: Transport
    var regionCode: String = "VN"
    var maxResults = 8
    /// Số lần tìm kiếm tối đa mỗi ngày trên mỗi thiết bị (mỗi lần tìm tốn khoảng 101 đơn vị hạn mức trên máy chủ)
    var dailySearchLimit = 60
    /// Thời gian tạm ngừng gọi sau khi máy chủ báo hết hạn mức
    var quotaCooldown: TimeInterval = 3_600

    static func fromBundle(_ bundle: Bundle = .main) -> YouTubeAPIConfiguration {
        func value(_ key: String) -> String? {
            guard let s = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t.isEmpty || t.contains("$(")) ? nil : t     // "$(...)" nghĩa là biến build chưa được điền
        }
        let region = value("MoodifyRegionCode") ?? "VN"
        if let host = value("MoodifyYouTubeProxyHost"), let url = URL(string: "https://\(host)") {
            return YouTubeAPIConfiguration(transport: .proxy(baseURL: url, token: value("MoodifyProxyToken")), regionCode: region)
        }
        #if DEBUG
        if let key = value("MoodifyYouTubeAPIKey") {
            return YouTubeAPIConfiguration(transport: .direct(apiKey: key), regionCode: region)
        }
        #endif
        return YouTubeAPIConfiguration(transport: .unconfigured, regionCode: region)
    }
}
