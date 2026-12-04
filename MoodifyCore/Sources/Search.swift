import Foundation

/// Chuẩn hóa để gõ không dấu vẫn khớp: "son tung" tìm được "Sơn Tùng", "dua nhau" tìm được "Đưa nhau"
enum SearchText {
    /// Bỏ dấu bằng cách tách ký tự tổ hợp (ơ -> o + dấu móc) rồi loại các dấu, nên không phụ thuộc ngôn ngữ của máy.
    /// Riêng "đ" không tách được nên đổi tay.
    static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            out.append(scalar)
        }
        return String(out).replacingOccurrences(of: "đ", with: "d")
    }

    static func tokens(_ s: String) -> [String] {
        fold(s).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

/// Cây tiền tố (trie): tìm mọi từ bắt đầu bằng một chuỗi với thời gian tỉ lệ độ dài chuỗi gõ vào,
/// không phụ thuộc số bài trong catalog. Mỗi nút giữ tập chỉ số bài đi qua nó.
final class Trie {
    private final class Node {
        var children: [Character: Node] = [:]
        var ids: Set<Int> = []
        var display: String?        // dạng hiển thị có dấu, chỉ có ở nút kết thúc một từ
    }
    private let root = Node()

    func insert(_ key: String, display: String, id: Int) {
        guard !key.isEmpty else { return }
        var node = root
        for ch in key {
            if let next = node.children[ch] { node = next } else {
                let next = Node(); node.children[ch] = next; node = next
            }
            node.ids.insert(id)
        }
        if node.display == nil { node.display = display }
    }

    /// Tập chỉ số bài có từ bắt đầu bằng `prefix`
    func ids(withPrefix prefix: String) -> Set<Int> {
        var node = root
        for ch in prefix {
            guard let next = node.children[ch] else { return [] }
            node = next
        }
        return node.ids
    }

    /// Gợi ý từ để hoàn thành (kiểu autocomplete), sắp theo thứ tự chữ cái
    func completions(prefix: String, limit: Int) -> [String] {
        var node = root
        for ch in prefix {
            guard let next = node.children[ch] else { return [] }
            node = next
        }
        var out: [String] = []
        func walk(_ n: Node, _ path: String) {
            if out.count >= limit { return }
            if path != prefix, let d = n.display { out.append(d) }
            for key in n.children.keys.sorted() {
                if out.count >= limit { return }
                if let child = n.children[key] { walk(child, path + String(key)) }
            }
        }
        walk(node, prefix)
        return out
    }
}

/// Chỉ mục tìm bài: tên bài, nghệ sĩ và nhãn (tag) đều được đưa vào trie
final class TrackIndex {
    private let trie = Trie()
    private let tracks: [Track]
    private let titleFolded: [String]
    private let artistFolded: [String]

    /// Số bài đã nạp vào chỉ mục (dùng để chẩn đoán khi tìm không ra)
    var count: Int { tracks.count }

    init(_ tracks: [Track]) {
        self.tracks = tracks
        self.titleFolded = tracks.map { SearchText.fold($0.title) }
        self.artistFolded = tracks.map { SearchText.fold($0.artist) }
        for (i, t) in tracks.enumerated() {
            // đưa về dạng ký tự dựng sẵn trước khi tách từ, kẻo dấu rời bị coi là dấu ngăn cách
            for source in ([t.title, t.artist] + t.tags).map({ $0.precomposedStringWithCanonicalMapping }) {
                for raw in source.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                    let word = String(raw)
                    trie.insert(SearchText.fold(word), display: word.lowercased(), id: i)
                }
            }
        }
    }

    /// Mỗi từ gõ vào được hiểu là tiền tố; kết quả là phần giao của các từ ("son chay" -> Sơn Tùng + Chạy ngay đi)
    func search(_ query: String, limit: Int = 30) -> [Track] {
        let toks = SearchText.tokens(query)
        guard !toks.isEmpty else { return [] }
        var found: Set<Int>?
        for t in toks {
            let m = trie.ids(withPrefix: t)
            found = found.map { $0.intersection(m) } ?? m
            if found!.isEmpty { return [] }
        }
        let q = toks.joined(separator: " ")
        func rank(_ i: Int) -> Int {
            if titleFolded[i].hasPrefix(q) { return 0 }
            if artistFolded[i].hasPrefix(q) { return 1 }
            if titleFolded[i].contains(q) { return 2 }
            return 3
        }
        return found!.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : tracks[a].title < tracks[b].title
        }
        .prefix(limit).map { tracks[$0] }
    }

    /// Gợi ý hoàn thành cho từ đang gõ dở (rỗng nếu người dùng vừa gõ dấu cách)
    func completions(for query: String, limit: Int = 6) -> [String] {
        guard !query.hasSuffix(" "), let last = SearchText.tokens(query).last else { return [] }
        return trie.completions(prefix: last, limit: limit)
    }
}

/// Trie construit à partir des résultats YouTube reçus pour la recherche courante.
final class YouTubeVideoIndex {
    private let trie = Trie()
    private let videos: [YouTubeVideo]
    private let titles: [String]
    private let channels: [String]

    init(_ videos: [YouTubeVideo]) {
        self.videos = videos
        self.titles = videos.map { SearchText.fold($0.title) }
        self.channels = videos.map { SearchText.fold($0.channelTitle) }
        for (i, video) in videos.enumerated() {
            for source in [video.title, video.channelTitle].map({ $0.precomposedStringWithCanonicalMapping }) {
                for raw in source.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                    let word = String(raw)
                    trie.insert(SearchText.fold(word), display: word.lowercased(), id: i)
                }
            }
        }
    }

    func search(_ query: String, limit: Int = 30) -> [YouTubeVideo] {
        let tokens = SearchText.tokens(query)
        guard !tokens.isEmpty else { return [] }
        var found: Set<Int>?
        for token in tokens {
            let matches = trie.ids(withPrefix: token)
            found = found.map { $0.intersection(matches) } ?? matches
            if found!.isEmpty { return [] }
        }
        let joined = tokens.joined(separator: " ")
        func rank(_ i: Int) -> Int {
            if titles[i].hasPrefix(joined) { return 0 }
            if channels[i].hasPrefix(joined) { return 1 }
            if titles[i].contains(joined) { return 2 }
            return 3
        }
        return found!.sorted { a, b in
            let left = rank(a), right = rank(b)
            return left != right ? left < right : videos[a].title < videos[b].title
        }
        .prefix(limit).map { videos[$0] }
    }

    func completions(for query: String, limit: Int = 6) -> [String] {
        guard !query.hasSuffix(" "), let last = SearchText.tokens(query).last else { return [] }
        return trie.completions(prefix: last, limit: limit)
    }
}
