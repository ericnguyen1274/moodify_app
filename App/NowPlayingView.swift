import SwiftUI
import SwiftData

/// Trang 3: màn hình đang phát. Moodify tự tìm video YouTube cho bài hát; người dùng có thể đổi bài hoặc chọn video khác.
/// Trình phát YouTube luôn hiện rõ (200x200) và không bị che khi đang phát, theo điều khoản YouTube.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var likedAll: [LikedTrack]
    @State private var showQueue = false
    @State private var showOthers = false

    private var likedIDs: Set<String> { Set(likedAll.map(\.trackID)) }

    var body: some View {
        ZStack {
            AppBackground(va: model.currentTrack?.va ?? model.cur).ignoresSafeArea()
            if let t = model.currentTrack {
                GeometryReader { geo in
                    let art = max(150, min(geo.size.width - 56, geo.size.height * 0.30, 230))
                    ViewThatFits(in: .vertical) {
                        content(t, art: art)
                        ScrollView { content(t, art: art) }.scrollIndicators(.hidden)
                    }
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 16) {
                    Text("Danh sách trống").font(.pop(18, .semibold))
                    PopButton(title: "Đóng") { dismiss() }.frame(maxWidth: 200)
                }
            }
        }
        .onChange(of: model.player.state) { _, s in
            // Đồng bộ khi hệ thống tự dừng hoặc tự phát (ví dụ có cuộc gọi đến)
            guard model.currentVideoID != nil, model.problem == nil else { return }
            if s == .paused, model.playing { model.playing = false }
            if s == .playing, !model.playing { model.playing = true }
        }
        .onAppear { model.nowPlayingAppeared() }
        .onDisappear { model.nowPlayingDisappeared() }
        .sheet(isPresented: $showQueue) {
            QueueSheet().environment(model)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showOthers) {
            OtherResultsSheet().environment(model)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
    }

    private func content(_ t: Track, art: CGFloat) -> some View {
        VStack(spacing: 14) {
            topBar(t)
            Spacer(minLength: 0)

            // Đĩa quay với ảnh bìa của video đang phát
            VinylDisc(track: t, coverVideoID: model.currentVideoID, playing: model.playing) { model.step($0) }
                .frame(width: art, height: art)
                .shadow(color: vaColor(t.va).opacity(0.55), radius: 26, y: 8)

            VStack(spacing: 3) {
                Text(t.title).font(.pop(22, .heavy, relativeTo: .title2)).multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.75)
                Text(t.artist).font(.pop(15, .medium, relativeTo: .subheadline)).foregroundStyle(.white.opacity(0.7))
                Text("Xoay đĩa để chuyển bài").font(.pop(11, .medium, relativeTo: .caption2)).foregroundStyle(.white.opacity(0.5))
            }

            playerBox(t)
            statusArea
            progress
            controls
            actionRow

            Spacer(minLength: 0)
            Button { showQueue = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "chevron.up")
                    Text("xem hành trình").font(.pop(13, .semibold, relativeTo: .footnote))
                }
                .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
    }

    private func frameBorder(_ t: Track, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
            LinearGradient(colors: [.white.opacity(0.6), vaColor(t.va).opacity(0.5), .white.opacity(0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
    }

    // MARK: Trình phát YouTube (bắt buộc hiển thị, tối thiểu 200x200)
    private var playerIsCovered: Bool {
        switch model.resolveState {
        case .idle, .searching, .needsChoice, .failed: return true
        case .loadingVideo, .ready: return false
        }
    }

    private func playerBox(_ t: Track) -> some View {
        ZStack {
            YouTubePlayerView(service: model.player)
            // Chỉ phủ lên khi CHƯA có video nào đang phát (đang tìm, cần chọn, hoặc lỗi)
            if playerIsCovered {
                Rectangle().fill(Color.black.opacity(0.9))
                VStack(spacing: 8) {
                    switch model.resolveState {
                    case .needsChoice:
                        Image(systemName: "list.bullet.rectangle").font(.system(size: 26))
                        Text("Chọn video phù hợp").font(.pop(12, .medium, relativeTo: .caption))
                    case .failed:
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 26)).foregroundStyle(.orange)
                        Text("Chưa phát được").font(.pop(12, .medium, relativeTo: .caption))
                    case .searching:
                        ProgressView()
                        Text("Đang tìm trên YouTube…").font(.pop(12, .medium, relativeTo: .caption))
                    default:
                        ProgressView()
                        Text("Đang chuẩn bị…").font(.pop(12, .medium, relativeTo: .caption))
                    }
                }
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .padding(12)
            }
        }
        .frame(width: 200, height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(frameBorder(t, radius: 20))
        .accessibilityLabel("Trình phát YouTube")
    }

    // MARK: Trạng thái: đang tìm, đang tải, đang phát, lỗi thân thiện
    @ViewBuilder private var statusArea: some View {
        switch model.resolveState {
        case .searching:
            statusText("Đang tìm trên YouTube…")
        case .loadingVideo:
            if model.player.state == .playing { playingBadge } else if model.playing { statusText("Đang tải video…") }
        case .ready:
            if model.player.state == .playing { playingBadge }
        case .needsChoice:
            problemCard("Mình chưa chắc video nào đúng bài này. Bạn chọn giúp mình một video nhé.", canRetry: false)
        case .failed:
            if let p = model.problem { problemCard(p.message, canRetry: true) }
        case .idle:
            EmptyView()
        }
    }

    private func statusText(_ s: String) -> some View {
        Text(s).font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.white.opacity(0.65))
    }

    private var playingBadge: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.green).frame(width: 8, height: 8)
            Text("Đang phát").font(.pop(12, .semibold, relativeTo: .caption))
        }
        .foregroundStyle(.white.opacity(0.8))
    }

    private func problemCard(_ message: String, canRetry: Bool) -> some View {
        VStack(spacing: 10) {
            Text(message).font(.pop(13, .medium, relativeTo: .footnote)).multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.9))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { problemButtons(canRetry: canRetry) }
                VStack(spacing: 8) { problemButtons(canRetry: canRetry) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .ledGlass(radius: 20, tint: .orange, glow: false)
    }

    @ViewBuilder private func problemButtons(canRetry: Bool) -> some View {
        if canRetry { pill("Thử lại", "arrow.clockwise", prominent: true) { model.retry() } }
        pill("Xem kết quả khác", "list.bullet") { showOthers = true }
        pill("Bài tiếp theo", "forward.end.fill") { model.step(1) }
    }

    private func pill(_ title: String, _ icon: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title).font(.pop(13, .semibold, relativeTo: .footnote))
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(.white)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing))
                } else {
                    Color.clear.ledGlass(radius: 20, tint: .purple, glow: false)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            pill("Đổi bài", "forward.end.fill") { model.step(1) }
            pill("Kết quả khác", "list.bullet") { showOthers = true }
        }
    }

    // MARK: Thanh trên, tiến trình, điều khiển
    private func topBar(_ t: Track) -> some View {
        HStack {
            BackButton(systemImage: "chevron.down", label: "Thu nhỏ") { dismiss() }
            Spacer()
            VStack(spacing: 0) {
                Text("Đang phát từ").font(.pop(11, .medium, relativeTo: .caption2)).foregroundStyle(.white.opacity(0.6))
                Text(model.planTitle).font(.pop(14, .bold, relativeTo: .subheadline)).lineLimit(1)
            }
            Spacer()
            Button { like(t) } label: {
                Image(systemName: likedIDs.contains(t.id) ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(likedIDs.contains(t.id) ? Color.pink : Color.white)
                    .frame(width: 44, height: 44)
                    .ledGlass(radius: 22, tint: .pink, glow: likedIDs.contains(t.id))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(likedIDs.contains(t.id) ? "Bỏ thích" : "Thích")
        }
    }

    private var progress: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                let total = model.totalTime
                let frac = CGFloat(total > 0 ? min(1, max(0, model.elapsedTime / total)) : 0)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, g.size.width * frac))
                        .shadow(color: .pink.opacity(0.7), radius: 6)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    guard total > 0 else { return }
                    model.seek(to: Double(min(max(0, v.location.x / g.size.width), 1)) * total)
                })
            }
            .frame(height: 6)
            .padding(.vertical, 8)
            HStack {
                Text(clock(model.elapsedTime))
                Spacer()
                Text(model.totalTime > 0 ? "-" + clock(model.totalTime - model.elapsedTime) : "--:--")
            }
            .font(.pop(12, .medium, relativeTo: .caption)).foregroundStyle(.white.opacity(0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tiến trình")
        .accessibilityValue(model.totalTime > 0 ? "\(clock(model.elapsedTime)) trên \(clock(model.totalTime))" : "Chưa có thông tin")
    }

    private var controls: some View {
        HStack(spacing: 14) {
            ctl("gobackward.10", "Lùi 10 giây") { model.seek(to: model.elapsedTime - 10) }
            ctl("backward.fill", "Bài trước", size: 26) { model.step(-1) }
            Button { model.togglePlay() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(.white))
                    .shadow(color: .white.opacity(0.5), radius: 16)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.playing ? "Tạm dừng" : "Phát")
            ctl("forward.fill", "Bài kế", size: 26) { model.step(1) }
            ctl("goforward.10", "Tới 10 giây") { model.seek(to: model.elapsedTime + 10) }
        }
    }

    private func ctl(_ icon: String, _ label: String, size: CGFloat = 22, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold)).frame(width: 40, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func like(_ t: Track) { _ = try? SessionStore(context: context).toggleLike(t.id) }
}

// MARK: - Kết quả khác trên YouTube
struct OtherResultsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Kết quả khác trên YouTube").font(.pop(20, .heavy, relativeTo: .title2))
                if let t = model.currentTrack {
                    Text("\(t.title) · \(t.artist)").font(.pop(13, .medium)).foregroundStyle(.white.opacity(0.7))
                }
                if model.loadingAlternatives {
                    HStack(spacing: 8) { ProgressView(); Text("Đang tìm…").font(.pop(13)) }
                }
                if let err = model.alternativesError {
                    Text(err).font(.pop(13)).foregroundStyle(.orange)
                }
                ForEach(Array(model.alternatives.prefix(5))) { rv in row(rv) }
                if model.alternatives.isEmpty, !model.loadingAlternatives, model.alternativesError == nil {
                    Text("Chưa có kết quả nào khác.").font(.pop(13)).foregroundStyle(.secondary)
                }
                PopButton(title: "Tìm lại trên YouTube", prominent: false) {
                    Task { await model.loadAlternatives(forceRefresh: true) }
                }
                Text("Mỗi lần tìm lại dùng một lượt tìm kiếm. Điểm số chỉ dựa vào tiêu đề, tên kênh và thông tin video; Moodify không khẳng định video nào là chính thức.")
                    .font(.pop(11)).foregroundStyle(.white.opacity(0.5))
            }
            .padding(20)
        }
        .task { await model.loadAlternatives() }
    }

    private func row(_ rv: RankedVideo) -> some View {
        let selected = model.currentVideoID == rv.video.videoID
        return Button {
            model.chooseVideo(rv)
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                AsyncImage(url: rv.video.thumbnailURL) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { Color.white.opacity(0.1) }
                }
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(rv.video.title).font(.pop(13, .semibold, relativeTo: .footnote)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(rv.video.channelTitle + (rv.video.durationSeconds.map { " · " + clock(Double($0)) } ?? ""))
                        .font(.pop(11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    if !rv.reasons.isEmpty {
                        Text(rv.reasons.prefix(3).joined(separator: " · "))
                            .font(.pop(10)).foregroundStyle(rv.isBad ? Color.orange : Color.white.opacity(0.45)).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pink) }
            }
            .padding(10)
            .ledGlass(radius: 18, tint: selected ? .pink : .purple, glow: false)
        }
        .buttonStyle(.plain)
    }
}

/// "Xem hành trình": đường đi cảm xúc, danh sách bài, lưu vào lịch sử
struct QueueSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var likedAll: [LikedTrack]
    @State private var incognito = false
    @State private var message: String?

    private var likedIDs: Set<String> { Set(likedAll.map(\.trackID)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Hành trình cảm xúc").font(.pop(20, .heavy, relativeTo: .title2))
                JourneyPath(tracks: model.plan, current: model.current)
                ForEach(Array(model.plan.enumerated()), id: \.element.id) { i, t in
                    TrackRow(track: t, trailing: AnyView(trailingIcon(for: t, index: i))) {
                        model.select(i)
                    }
                }
                Toggle("Tự động phát tiếp bằng bài gợi ý", isOn: Binding(get: { model.autoplayMore }, set: { model.autoplayMore = $0 }))
                    .font(.pop(15, .semibold)).tint(.pink)
                let next = model.upNext(limit: 5)
                if !next.isEmpty {
                    HStack(spacing: 6) { Image(systemName: "sparkles"); Text("Gợi ý tiếp theo").font(.pop(16, .bold, relativeTo: .headline)) }
                        .padding(.top, 6)
                    ForEach(next) { t in
                        TrackRow(track: t, trailing: AnyView(Image(systemName: "plus.circle").font(.system(size: 22)).foregroundStyle(Color.white.opacity(0.8)))) {
                            model.enqueue(t)
                        }
                    }
                }
                Toggle("Không lưu buổi này", isOn: $incognito).font(.pop(15, .semibold)).tint(.pink)
                PopButton(title: "Lưu vào lịch sử") { save() }
                if let message { Text(message).font(.pop(12)).foregroundStyle(.secondary) }
                Text("Nhạc phát qua trình phát YouTube chính thức nên cần giữ ứng dụng mở và màn hình sáng.")
                    .font(.pop(12)).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    @ViewBuilder private func trailingIcon(for t: Track, index i: Int) -> some View {
        if likedIDs.contains(t.id) {
            Image(systemName: "heart.fill").foregroundStyle(Color.pink)
        } else if i == model.current {
            Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.white.opacity(0.8))
        }
    }

    private func save() {
        guard !incognito else { message = "Chế độ không lưu: buổi này sẽ không vào lịch sử."; return }
        let ids = model.plan.map(\.id)
        let draft = SessionDraft(
            timeSlot: model.timeSlot, mode: model.mode,
            goal: model.mode == .emotionAI ? model.goal : nil,
            start: model.cur, confidence: model.confidence, userAdjusted: model.userAdjusted,
            trackIDs: ids, liked: Set(ids).intersection(likedIDs), skipped: model.skipped)
        do { try SessionStore(context: context).save(draft); message = "Đã lưu vào lịch sử." }
        catch { message = "Không lưu được: \(error.localizedDescription)" }
    }
}
