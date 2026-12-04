import SwiftUI
import SwiftData
import Observation

@main
struct MoodifyApp: App {
    init() { Pop.registerFonts() }
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [Session.self, SessionItem.self, LikedTrack.self])
    }
}

enum ResolveState: Equatable { case idle, searching, loadingVideo, ready, needsChoice, failed }

/// Trạng thái dùng chung giữa các màn hình
@Observable
final class AppModel {
    var catalog: Catalog = CatalogStore.load()
    var mode: Mode = .emotionAI
    var cur = VA(-0.3, -0.2)
    var confidence = 0.5
    var userAdjusted = false
    var goal: Goal = .sleep
    var timeSlot = "22:30"

    var plan: [Track] = []
    var planTitle = ""
    var skipped: Set<String> = []
    var current = 0
    var playing = false
    var autoplayMore = true                // hết danh sách thì tự thêm bài gợi ý, như YouTube
    var taste = TasteProfile.empty
    @ObservationIgnored private var recent: [String] = []

    // Phát nhạc từ YouTube: tìm video tự động, người dùng có thể đổi
    var resolveState: ResolveState = .idle
    var currentVideoID: String?
    var alternatives: [RankedVideo] = []
    var alternativesError: String?
    var loadingAlternatives = false
    var problem: PlaybackProblem?
    var isGeneratingMoodPlaylist = false
    var moodPlaylistError: String?

    var showWelcome = true                 // trang chào luôn hiện đầu tiên mỗi lần mở app
    var showNowPlaying = false
    var nowPlayingVisible = false
    var showSupport = false

    let player = PlaybackService()
    let youtube = YouTubeSearchService(config: .fromBundle())
    @ObservationIgnored private var needsLoad = false
    @ObservationIgnored private var resolveTask: Task<Void, Never>?

    init() {
        player.onEnded = { [weak self] in self?.step(1) }
        player.onPlaying = { [weak self] in self?.handlePlaying() }
        player.onFailure = { [weak self] code in self?.handlePlayerFailure(code) }
    }

    var currentTrack: Track? { plan.indices.contains(current) ? plan[current] : nil }
    var elapsedTime: Double { player.currentTime }
    var totalTime: Double { player.duration }

    func track(_ id: String) -> Track? {
        if let track = catalog.track(id) { return track }
        let prefix = "youtube:"
        guard id.hasPrefix(prefix),
              let video = youtube.cache.video(videoID: String(id.dropFirst(prefix.count))) else { return nil }
        return Track(id: id, title: video.title, artist: video.channelTitle, youtubeID: video.videoID,
                     valence: 0, arousal: 0)
    }

    func track(for video: YouTubeVideo, va: VA = VA(0, 0)) -> Track {
        Track(id: "youtube:\(video.videoID)", title: video.title, artist: video.channelTitle,
              youtubeID: video.videoID, valence: va.valence, arousal: va.arousal)
    }

    // MARK: Điều khiển phát
    func startPlan(_ tracks: [Track], title: String) {
        guard !tracks.isEmpty else { return }
        plan = tracks; planTitle = title; skipped = []
        current = 0; playing = true; problem = nil
        showNowPlaying = true
        loadCurrent()
    }

    func step(_ d: Int) {
        guard !plan.isEmpty else { return }
        if d > 0, current == plan.count - 1, autoplayMore {
            plan += upNext(limit: 8)             // như "tự động phát" của YouTube
        }
        current = (current + d + plan.count) % plan.count
        playing = true
        loadCurrent()
    }

    func select(_ i: Int) {
        guard plan.indices.contains(i) else { return }
        current = i; playing = true
        loadCurrent()
    }

    func togglePlay() { setPlaying(!playing) }

    func setPlaying(_ on: Bool) {
        playing = on
        guard currentVideoID != nil, problem == nil else { return }
        if on { player.play() } else { player.pause() }
    }

    func seek(to seconds: Double) {
        guard currentVideoID != nil else { return }
        let upper = player.duration > 0 ? player.duration : seconds
        player.seek(to: min(max(0, seconds), upper))
    }

    /// Trình phát YouTube chỉ nạp video khi trang đang phát đã hiện, vì player phải nhìn thấy được
    func nowPlayingAppeared() {
        nowPlayingVisible = true
        if needsLoad { loadCurrent() } else if playing, currentVideoID != nil, problem == nil { player.play() }
    }

    func nowPlayingDisappeared() {
        nowPlayingVisible = false
        if currentVideoID != nil { setPlaying(false) }   // YouTube không cho phát khi trình phát bị ẩn
    }

    // MARK: Tự động tìm và nạp video
    private func loadCurrent() {
        resolveTask?.cancel()
        problem = nil; alternatives = []; alternativesError = nil; currentVideoID = nil
        guard let t = currentTrack else { player.pause(); resolveState = .idle; needsLoad = false; return }
        recordPlay(t.id)
        guard nowPlayingVisible else { needsLoad = true; resolveState = .idle; return }
        needsLoad = false
        resolveState = .searching
        resolveTask = Task { @MainActor [weak self] in await self?.resolve(t) }
    }

    @MainActor private func resolve(_ t: Track) async {
        do {
            let outcome = try await youtube.resolve(for: t)
            guard !Task.isCancelled, currentTrack?.id == t.id else { return }
            alternatives = outcome.ranked
            if let best = outcome.best { startVideo(best.video.videoID) } else { resolveState = .needsChoice }
        } catch let e as YouTubeSearchError {
            guard !Task.isCancelled, currentTrack?.id == t.id else { return }
            fail(PlaybackProblem.from(e))
        } catch {
            guard !Task.isCancelled, currentTrack?.id == t.id else { return }
            fail(PlaybackProblem(kind: .invalidResponse))
        }
    }

    private func startVideo(_ id: String) {
        currentVideoID = id
        resolveState = .loadingVideo
        player.load(id, autoplay: playing)
    }

    private func fail(_ p: PlaybackProblem) {
        problem = p; resolveState = .failed; playing = false
    }

    private func handlePlaying() {
        resolveState = .ready; problem = nil
        if let id = currentVideoID, let t = currentTrack { youtube.cache.rememberChosen(id, for: t.id) }
    }

    /// Video không phát được: KHÔNG tự chuyển bài. Ghi nhớ video lỗi rồi hỏi người dùng muốn làm gì.
    private func handlePlayerFailure(_ code: Int) {
        let p = PlaybackProblem.fromPlayer(code: code)
        if p.blamesVideo, let id = currentVideoID {
            youtube.cache.markBad(id)
            if let t = currentTrack, youtube.cache.chosenVideoID(for: t.id) == id { youtube.cache.clearChosen(for: t.id) }
        }
        fail(p)
    }

    /// Nút "Thử lại": tìm lại (bỏ qua video đã báo lỗi) hoặc thử lại khi mạng hồi phục
    func retry() {
        guard let t = currentTrack else { return }
        resolveTask?.cancel()
        problem = nil; playing = true; resolveState = .searching
        resolveTask = Task { @MainActor [weak self] in await self?.resolve(t) }
    }

    /// Người dùng chọn một video khác trong danh sách kết quả
    func chooseVideo(_ rv: RankedVideo) {
        guard let t = currentTrack else { return }
        resolveTask?.cancel()
        problem = nil; playing = true
        youtube.cache.rememberChosen(rv.video.videoID, for: t.id)
        startVideo(rv.video.videoID)
    }

    /// Nạp danh sách 3–5 kết quả khác (dùng cache nếu có, chỉ gọi API khi cần)
    @MainActor func loadAlternatives(forceRefresh: Bool = false) async {
        guard let t = currentTrack else { return }
        if !forceRefresh, alternatives.count >= 2 { return }
        loadingAlternatives = true; alternativesError = nil
        defer { loadingAlternatives = false }
        do {
            let ranked = try await youtube.search(track: t, forceRefresh: forceRefresh)
            guard currentTrack?.id == t.id else { return }
            alternatives = ranked
        } catch let e as YouTubeSearchError {
            alternativesError = PlaybackProblem.from(e).message
        } catch {
            alternativesError = PlaybackProblem(kind: .invalidResponse).message
        }
    }

    // MARK: Gợi ý của Moodify (chạy trên máy)
    struct AIList: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let va: VA
        let tracks: [Track]
    }

    private func recordPlay(_ id: String) {
        guard recent.last != id else { return }
        recent.append(id)
        if recent.count > 50 { recent.removeFirst(recent.count - 50) }
        taste.recent = recent
    }

    /// Nạp lại catalog sau khi tải bản mới từ máy chủ
    func reloadCatalog() {
        catalog = CatalogStore.load()
    }

    func refreshTaste(liked: Set<String>, skipped: Set<String>) {
        taste = TasteProfile.build(catalog: catalog, liked: liked, skipped: skipped.union(self.skipped), recent: recent)
    }

    /// Bài nên phát tiếp, giống bài cuối của danh sách đang phát
    func upNext(limit: Int = 8) -> [Track] {
        guard let last = plan.last ?? currentTrack else { return [] }
        return Suggester(catalog: catalog).tracks(near: last.va, profile: taste, seed: last, limit: limit,
                                                  excluding: Set(plan.map(\.id)))
    }

    func enqueue(_ t: Track) {
        guard !plan.contains(where: { $0.id == t.id }) else { return }
        plan.append(t)
    }

    /// Các danh sách do Moodify gợi ý, hiện cạnh playlist có sẵn
    func aiLists(now: Date = Date()) -> [AIList] {
        let sg = Suggester(catalog: catalog)
        let hour = Calendar.current.component(.hour, from: now)
        var out: [AIList] = []

        let prior = TimeOfDay.prior(hour: hour)
        let target = VA((prior.valence + cur.valence) / 2, (prior.arousal + cur.arousal) / 2)
        let a = sg.tracks(near: target, profile: taste, limit: 15)
        if a.count >= 3 {
            out.append(AIList(id: "now", title: "Hợp với \(TimeOfDay.label(hour: hour))",
                              subtitle: "Theo giờ nghe và tâm trạng gần đây", icon: "sparkles", va: target, tracks: a))
        }
        if taste.hasTaste, let c = taste.center {
            let b = sg.tracks(near: c, profile: taste, limit: 15)
            if b.count >= 3 {
                out.append(AIList(id: "taste", title: "Giống gu của bạn",
                                  subtitle: "Từ những bài bạn đã thích", icon: "heart.text.square.fill", va: c, tracks: b))
            }
        }
        if let seed = currentTrack ?? recent.last.flatMap({ catalog.track($0) }) {
            let c = sg.tracks(near: seed.va, profile: taste, seed: seed, limit: 15)
            if c.count >= 3 {
                out.append(AIList(id: "seed", title: "Giống “\(seed.title)”",
                                  subtitle: "Từ bài bạn vừa nghe", icon: "wand.and.stars", va: seed.va, tracks: c))
            }
        }
        return out
    }

    func playAIList(_ l: AIList) {
        mode = .emotionAI; cur = l.va; confidence = 1; goal = .accompany
        startPlan(l.tracks, title: l.title)
    }

    // MARK: Lối tắt phát
    func play(track t: Track) {
        let rest = Recommender(catalog: catalog).plan(from: t.va, to: t.va, count: 7, excluding: [t.id])
        mode = .selfPick; cur = t.va; confidence = 1
        startPlan([t] + rest, title: t.title)
    }

    @MainActor func playMood(_ va: VA, name: String, goal: Goal = .accompany) async -> Bool {
        isGeneratingMoodPlaylist = true
        moodPlaylistError = nil
        defer { isGeneratingMoodPlaylist = false }

        do {
            let query = YouTubeMoodQuery.make(for: va, goal: goal)
            let videos = try await youtube.search(query: query)
            guard !videos.isEmpty else {
                moodPlaylistError = PlaybackProblem.from(.noResults).message
                return false
            }
            let target = goal.target(from: va)
            let tracks = videos.prefix(8).map { track(for: $0, va: target) }
            mode = .emotionAI
            cur = va
            self.goal = goal
            startPlan(tracks, title: name)
            return true
        } catch let error as YouTubeSearchError {
            moodPlaylistError = PlaybackProblem.from(error).message
            return false
        } catch {
            moodPlaylistError = PlaybackProblem(kind: .invalidResponse).message
            return false
        }
    }

    /// Luồng 1 của "không gian riêng tư": playlist có sẵn
    func playPreset(_ p: Preset) {
        let tracks = p.tracks(in: catalog)
        guard !tracks.isEmpty else { return }
        let n = Double(tracks.count)
        mode = .selfPick
        cur = VA(tracks.map(\.valence).reduce(0, +) / n, tracks.map(\.arousal).reduce(0, +) / n)
        confidence = 1
        startPlan(tracks, title: p.title)
    }

    /// Luồng 2: đúng những bài người dùng tự chọn, không tự thêm bài khác
    func playSelection(_ tracks: [Track], title: String) {
        guard let first = tracks.first else { return }
        mode = .selfPick; cur = first.va; confidence = 1
        startPlan(tracks, title: title)
    }
}

enum AppTab: String, CaseIterable {
    case home, favorites, history
    var title: String { self == .home ? "Nghe" : (self == .favorites ? "Yêu thích" : "Lịch sử") }
    var icon: String { self == .home ? "waveform" : (self == .favorites ? "heart" : "clock") }
    var iconFilled: String { self == .home ? "waveform" : (self == .favorites ? "heart.fill" : "clock.fill") }
}

struct RootView: View {
    @State private var model = AppModel()
    @State private var tab: AppTab = .home
    @Environment(\.scenePhase) private var scenePhase
    @Query private var likedAll: [LikedTrack]
    @Query private var itemsAll: [SessionItem]

    var body: some View {
        ZStack {
            AppBackground(va: model.currentTrack?.va ?? model.cur).ignoresSafeArea()
            if model.showWelcome {
                OnboardingView { withAnimation(.easeInOut(duration: 0.6)) { model.showWelcome = false } }
                    .transition(.opacity)
            } else {
                mainContent
                    .transition(.opacity)
            }
        }
        .environment(model)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $model.showSupport) { SupportView().environment(model) }
        .fullScreenCover(isPresented: $model.showNowPlaying) { NowPlayingView().environment(model) }
        .onChange(of: scenePhase) { _, phase in
            // YouTube không cho phát nền: rời ứng dụng thì dừng
            if phase != .active, model.currentVideoID != nil { model.setPlaying(false) }
        }
        .task { if await CatalogStore.refreshFromServer() { model.reloadCatalog() } }
        .onChange(of: likedAll.map(\.trackID)) { _, _ in refreshTaste() }
        .onChange(of: itemsAll.count) { _, _ in refreshTaste() }
        .onAppear { refreshTaste() }
    }

    private func refreshTaste() {
        model.refreshTaste(liked: Set(likedAll.map(\.trackID)),
                           skipped: Set(itemsAll.filter(\.skipped).map(\.trackID)))
    }

    private var mainContent: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: HomeView()
                case .favorites: FavoritesView()
                case .history: HistoryView()
                }
            }
            VStack(spacing: 10) {
                if model.currentTrack != nil { MiniPlayer() }
                GlassTabBar(tab: $tab)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }
}

struct GlassTabBar: View {
    @Binding var tab: AppTab
    var body: some View {
        HStack {
            ForEach(AppTab.allCases, id: \.self) { t in
                Button { tab = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab == t ? t.iconFilled : t.icon).font(.system(size: 20, weight: .semibold))
                        Text(t.title).font(.pop(11, .semibold, relativeTo: .caption2))
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(tab == t ? Color.white : Color.white.opacity(0.55))
                    .shadow(color: tab == t ? Color.pink.opacity(0.9) : .clear, radius: 8)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
        .padding(.vertical, 10)
        .ledGlass(radius: 28, tint: .purple)
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let t = model.currentTrack {
            HStack(spacing: 12) {
                TrackArt(track: t, videoID: model.currentVideoID).frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.title).font(.pop(14, .bold, relativeTo: .subheadline)).lineLimit(1)
                    Text(t.artist).font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button {
                    // Trình phát YouTube phải hiện trên màn hình, nên mở trang đang phát rồi mới phát
                    model.showNowPlaying = true
                    model.setPlaying(true)
                } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mở trang đang phát")
            }
            .padding(10)
            .ledGlass(radius: 24, tint: vaColor(t.va))
            .contentShape(Rectangle())
            .onTapGesture { model.showNowPlaying = true }
        }
    }
}
