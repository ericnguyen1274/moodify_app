import SwiftUI

/// Chế độ 1: người dùng tự chọn nhạc, không cần kể về cảm xúc.
/// Hai luồng: (1) playlist có sẵn, (2) tự chọn bài bằng ô gõ có gợi ý (trie).
struct PrivateSpaceView: View {
    @Environment(AppModel.self) private var model
    let onClose: () -> Void

    private enum Section { case menu, presets, search }
    @State private var section: Section = .menu

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    BackButton {
                        if section == .menu { onClose() } else { withAnimation(.easeInOut) { section = .menu } }
                    }
                    Spacer()
                }
                switch section {
                case .menu: menu
                case .presets: PresetsList()
                case .search: TrackSearchView()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 190)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Không gian\nriêng tư").font(.pop(34, .heavy, relativeTo: .largeTitle))
            Text("Bạn chọn nhạc theo ý mình. Ở đây Moodify không hỏi về cảm xúc của bạn.")
                .font(.pop(14)).foregroundStyle(.white.opacity(0.75))
            optionCard(icon: "rectangle.stack.fill", title: "Playlist",
                       text: "Moodify gợi ý cho bạn, cùng V-pop mới nhất, rap Âu Mỹ, piano nhẹ nhàng, nhạc Trung Hoa…", tint: .purple) {
                withAnimation(.easeInOut) { section = .presets }
            }
            optionCard(icon: "magnifyingglass", title: "Tự chọn bài hát",
                       text: "Gõ tên bài hoặc nghệ sĩ, gõ không dấu cũng được, có gợi ý ngay khi bạn gõ.", tint: .pink) {
                withAnimation(.easeInOut) { section = .search }
            }
        }
    }

    private func optionCard(icon: String, title: String, text: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 24, weight: .semibold)).frame(width: 56, height: 56)
                    .background(Circle().fill(tint.opacity(0.35)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.pop(18, .heavy, relativeTo: .headline))
                    Text(text).font(.pop(13)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.6))
            }
            .padding(16)
            .ledGlass(radius: 26, tint: tint)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Luồng 1: playlist có sẵn
struct PresetsList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lists = model.aiLists()
        VStack(alignment: .leading, spacing: 18) {
            Text("Playlist").font(.pop(26, .heavy, relativeTo: .title))

            // Do Moodify gợi ý (tính trên máy, dựa vào giờ nghe, tâm trạng và gu của bạn)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("Moodify gợi ý").font(.pop(18, .bold, relativeTo: .title3))
                }
                if lists.isEmpty {
                    Text("Nghe và thích vài bài, Moodify sẽ hiểu gu của bạn và gợi ý ở đây.")
                        .font(.pop(13)).foregroundStyle(.white.opacity(0.7))
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .ledGlass(radius: 20, tint: .pink, glow: false)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                        ForEach(lists) { l in
                            Button { model.playAIList(l) } label: { AIListCard(list: l) }.buttonStyle(.plain)
                        }
                    }
                }
            }

            // Playlist có sẵn từ YouTube
            VStack(alignment: .leading, spacing: 10) {
                Text("Từ YouTube").font(.pop(18, .bold, relativeTo: .title3))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                    ForEach(Preset.all) { p in
                        let count = p.tracks(in: model.catalog).count
                        Button { model.playPreset(p) } label: { PresetCard(preset: p, count: count) }
                            .buttonStyle(.plain)
                            .disabled(count == 0)
                            .opacity(count == 0 ? 0.5 : 1)
                    }
                }
                if model.catalog.tracks.isEmpty {
                    Text("Chưa nạp được catalog.csv.").font(.pop(12)).foregroundStyle(.orange)
                }
            }
        }
    }
}

struct AIListCard: View {
    let list: AppModel.AIList
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [vaColor(list.va), vaColor(VA(-list.va.valence * 0.4, list.va.arousal)).opacity(0.6), .black.opacity(0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: list.icon).font(.system(size: 34, weight: .bold)).foregroundStyle(.white.opacity(0.35))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(14)
            Text("AI").font(.pop(10, .heavy, relativeTo: .caption2))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(0.25)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(14)
            VStack(alignment: .leading, spacing: 2) {
                Text(list.title).font(.pop(16, .heavy, relativeTo: .headline)).lineLimit(2).multilineTextAlignment(.leading)
                Text(list.subtitle).font(.pop(11, .medium, relativeTo: .caption2)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                Text("\(list.tracks.count) bài").font(.pop(12, .semibold, relativeTo: .caption)).foregroundStyle(.white.opacity(0.8))
            }
            .padding(14)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .shadow(color: vaColor(list.va).opacity(0.5), radius: 14, y: 6)
    }
}

struct PresetCard: View {
    let preset: Preset
    let count: Int
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [vaColor(preset.va), vaColor(VA(-preset.va.valence * 0.4, preset.va.arousal)).opacity(0.6), .black.opacity(0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: preset.icon).font(.system(size: 34, weight: .bold)).foregroundStyle(.white.opacity(0.3))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(14)
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.title).font(.pop(16, .heavy, relativeTo: .headline)).lineLimit(2).multilineTextAlignment(.leading)
                Text(preset.subtitle).font(.pop(11, .medium, relativeTo: .caption2)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Text(count == 0 ? "Chưa có bài" : "\(count) bài").font(.pop(12, .semibold, relativeTo: .caption)).foregroundStyle(.white.opacity(0.8))
            }
            .padding(14)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .shadow(color: vaColor(preset.va).opacity(0.45), radius: 14, y: 6)
    }
}

// MARK: - Luồng 2: tìm video YouTube trực tiếp, lọc và gợi ý bằng trie
struct TrackSearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var queue: [Track] = []
    @State private var videoIndex = YouTubeVideoIndex([])
    @State private var isSearching = false
    @State private var searchError: String?

    private var results: [YouTubeVideo] { videoIndex.search(query) }
    private var completions: [String] { videoIndex.completions(for: query) }
    private var isBlank: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tự chọn bài hát").font(.pop(26, .heavy, relativeTo: .title))

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Tìm bài hát hoặc nghệ sĩ trên YouTube…", text: $query)
                    .font(.pop(15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Xóa")
                }
            }
            .padding(14)
            .ledGlass(radius: 18, tint: .pink, glow: false)

            if !queue.isEmpty { queueBar }

            if !isBlank {
                if !completions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(completions, id: \.self) { w in
                                Button { apply(w) } label: {
                                    Text(w).font(.pop(13, .semibold, relativeTo: .footnote))
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .ledGlass(radius: 18, tint: .purple, glow: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if isSearching {
                    Text("Đang tìm trên YouTube…").font(.pop(13)).foregroundStyle(.secondary)
                }
                if let searchError {
                    Text(searchError).font(.pop(13)).foregroundStyle(.orange)
                }
                if results.isEmpty, !isSearching, searchError == nil {
                    Text(query.count < 2 ? "Nhập ít nhất 2 ký tự để tìm." : "Không tìm thấy video phù hợp.")
                        .font(.pop(14)).foregroundStyle(.secondary)
                }
                ForEach(results) { video in row(video) }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Gõ tên bài hát hoặc nghệ sĩ. Kết quả được tìm trực tiếp trên YouTube; Trie gợi ý nhanh từ các kết quả đã tải.")
                        .font(.pop(13)).foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 8) {
                        ForEach(["son tung", "piano", "rap", "queen"], id: \.self) { s in
                            Button { query = s } label: {
                                Text(s).font(.pop(13, .semibold, relativeTo: .footnote))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .ledGlass(radius: 18, tint: .purple, glow: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

        }
        .task(id: query) { await searchYouTube(query) }
    }

    private var queueBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Hàng chờ của bạn: \(queue.count) bài").font(.pop(14, .bold, relativeTo: .subheadline))
                Spacer()
                Button("Xóa hết") { queue.removeAll() }.font(.pop(13, .semibold)).foregroundStyle(.white.opacity(0.7))
            }
            PopButton(title: "Phát hàng chờ") { model.playSelection(queue, title: "Danh sách của bạn") }
        }
        .padding(14)
        .ledGlass(radius: 22, tint: .pink)
    }

    private func row(_ video: YouTubeVideo) -> some View {
        let t = model.track(for: video)
        let inQueue = queue.contains { $0.id == t.id }
        return HStack(spacing: 6) {
            Button { model.playSelection([t], title: t.title) } label: {
                HStack(spacing: 12) {
                    TrackArt(track: t, videoID: video.videoID).frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(.pop(15, .semibold, relativeTo: .subheadline)).lineLimit(1)
                        Text(video.channelTitle).font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { toggle(t) } label: {
                Image(systemName: inQueue ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 24))
                    .foregroundStyle(inQueue ? Color.pink : Color.white.opacity(0.8))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(inQueue ? "Bỏ khỏi hàng chờ" : "Thêm vào hàng chờ")
        }
        .padding(10)
        .ledGlass(radius: 20, tint: vaColor(t.va), glow: false)
    }

    private func toggle(_ t: Track) {
        if let i = queue.firstIndex(where: { $0.id == t.id }) { queue.remove(at: i) } else { queue.append(t) }
    }

    @MainActor private func searchYouTube(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 120 else {
            videoIndex = YouTubeVideoIndex([])
            isSearching = false
            searchError = trimmed.count > 120 ? PlaybackProblem.from(.invalidQuery).message : nil
            return
        }

        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        isSearching = true
        searchError = nil
        do {
            let videos = try await model.youtube.search(query: trimmed)
            guard !Task.isCancelled else { return }
            videoIndex = YouTubeVideoIndex(videos)
            isSearching = false
        } catch let error as YouTubeSearchError {
            guard !Task.isCancelled else { return }
            searchError = PlaybackProblem.from(error).message
            isSearching = false
        } catch {
            guard !Task.isCancelled else { return }
            searchError = PlaybackProblem(kind: .invalidResponse).message
            isSearching = false
        }
    }

    /// Thay từ đang gõ dở bằng từ gợi ý
    private func apply(_ word: String) {
        var parts = query.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.isEmpty { parts = [word] } else { parts[parts.count - 1] = word }
        query = parts.joined(separator: " ") + " "
    }
}
