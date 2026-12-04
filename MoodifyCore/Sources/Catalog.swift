import Foundation

/// Nạp catalog từ file CSV trong bundle (catalog.csv do script Python tạo ra).
/// Cột bắt buộc: id,title,artist,valence,arousal. Cột tùy chọn: youtubeID (có thể trống, app sẽ tự tìm trên YouTube),tags (cách nhau bằng ;),year,lastSearchDate
struct Catalog {
    let tracks: [Track]
    private let byID: [String: Track]

    init(tracks: [Track]) {
        self.tracks = tracks
        self.byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    init(bundle: Bundle = .main, resource: String = "catalog") throws {
        guard let url = bundle.url(forResource: resource, withExtension: "csv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        self.init(tracks: Catalog.parse(csv: try String(contentsOf: url, encoding: .utf8)))
    }

    func track(_ id: String) -> Track? { byID[id] }

    // MARK: CSV
    static func parse(csv text: String) -> [Track] {
        let rows = parseRows(text)
        guard let header = rows.first else { return [] }
        var col: [String: Int] = [:]
        for (i, name) in header.enumerated() { col[name.trimmingCharacters(in: .whitespaces)] = i }
        func get(_ r: [String], _ name: String) -> String? {
            guard let i = col[name], i < r.count else { return nil }
            return r[i]
        }
        return rows.dropFirst().compactMap { r in
            guard let id = get(r, "id"), let title = get(r, "title"), let artist = get(r, "artist"),
                  let v = get(r, "valence").flatMap({ Double($0) }),
                  let a = get(r, "arousal").flatMap({ Double($0) }) else { return nil }
            let yt = get(r, "youtubeID") ?? ""
            let tags = (get(r, "tags") ?? "").split(separator: ";")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
            return Track(id: id, title: title, artist: artist, youtubeID: yt.isEmpty ? nil : yt,
                         valence: v, arousal: a, tags: tags, year: get(r, "year").flatMap { Int($0) },
                         lastSearchDate: get(r, "lastSearchDate").flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    /// Bộ đọc CSV nhỏ, hiểu dấu ngoặc kép và ngoặc kép lồng ("")
    static func parseRows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { inQuotes = false }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n": row.append(field); field = ""; rows.append(row); row = []
                case "\r": break
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
