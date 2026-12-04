import SwiftUI
import SwiftData
import Charts

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \Session.date, order: .reverse) private var sessions: [Session]
    @State private var selected: Session?
    @State private var confirmDelete = false

    var body: some View {
        if let s = selected {
            SessionDetailView(session: s) { selected = nil }
        } else {
            list
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Lịch sử\ncủa bạn").font(.pop(34, .heavy, relativeTo: .largeTitle))

                if sessions.isEmpty {
                    Text("Chưa có buổi nào được lưu. Tạo một playlist, bấm “xem hành trình” rồi lưu vào lịch sử.")
                        .font(.pop(14)).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Xu hướng cảm xúc").font(.pop(16, .bold, relativeTo: .headline))
                        Chart {
                            ForEach(Array(sessions.reversed())) { s in
                                LineMark(x: .value("Ngày", s.date), y: .value("Giá trị", s.startValence),
                                         series: .value("Chỉ số", "Nhẹ lòng"))
                                    .foregroundStyle(by: .value("Chỉ số", "Nhẹ lòng"))
                                LineMark(x: .value("Ngày", s.date), y: .value("Giá trị", s.startArousal),
                                         series: .value("Chỉ số", "Năng lượng"))
                                    .foregroundStyle(by: .value("Chỉ số", "Năng lượng"))
                            }
                        }
                        .chartYScale(domain: -1...1)
                        .chartForegroundStyleScale(["Nhẹ lòng": Color.pink, "Năng lượng": Color.cyan])
                        .frame(height: 170)
                    }
                    .padding(16)
                    .ledGlass(radius: 24, tint: .purple)

                    ForEach(sessions) { s in
                        Button { selected = s } label: {
                            HStack(spacing: 12) {
                                Circle().fill(vaColor(s.start)).frame(width: 20, height: 20)
                                    .shadow(color: vaColor(s.start), radius: 6)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(s.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.pop(15, .semibold, relativeTo: .subheadline))
                                    Text("\(s.items.count) bài · \(s.items.filter(\.liked).count) đã thích")
                                        .font(.pop(12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .ledGlass(radius: 20, tint: vaColor(s.start), glow: false)
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Dữ liệu của bạn").font(.pop(16, .bold, relativeTo: .headline))
                    Text("Toàn bộ lịch sử chỉ nằm trên máy này. Ứng dụng không gửi nội dung trò chuyện hay cảm xúc của bạn lên máy chủ. Ứng dụng không phải công cụ chẩn đoán.")
                        .font(.pop(13)).foregroundStyle(.white.opacity(0.75))
                    PopButton(title: "Xóa toàn bộ lịch sử", prominent: false) { confirmDelete = true }
                    PopButton(title: "Xem lại màn hình chào", prominent: false) { withAnimation(.easeInOut(duration: 0.6)) { model.showWelcome = true } }
                }
                .padding(16)
                .ledGlass(radius: 24, tint: .purple, glow: false)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 190)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .confirmationDialog("Xóa vĩnh viễn toàn bộ lịch sử?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Xóa tất cả", role: .destructive) { try? SessionStore(context: context).deleteEverything() }
        }
    }
}

struct SessionDetailView: View {
    let session: Session
    let onBack: () -> Void
    @Environment(AppModel.self) private var model

    private var items: [SessionItem] { session.items.sorted { $0.order < $1.order } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack { BackButton(action: onBack); Spacer() }
                Text(session.date.formatted(date: .complete, time: .omitted)).font(.pop(24, .heavy, relativeTo: .title))
                ForEach(items, id: \.order) { it in
                    if let t = model.track(it.trackID) {
                        TrackRow(track: t, trailing: AnyView(
                            Image(systemName: it.liked ? "heart.fill" : "").foregroundStyle(Color.pink)
                        )) { model.play(track: t) }
                    }
                }
                Text("Nghe lại").font(.pop(18, .bold, relativeTo: .title3)).padding(.top, 8)
                PopButton(title: "Nghe lại y nguyên") { replay(items, "Nghe lại y nguyên") }
                PopButton(title: "Chỉ nghe bài đã thích", prominent: false) { replay(items.filter(\.liked), "Bài đã thích") }
                PopButton(title: "Cùng tâm trạng, bài mới", prominent: false) {
                    let fresh = Recommender(catalog: model.catalog).plan(
                        from: session.start, goal: session.goal ?? .accompany, count: 8,
                        excluding: Set(items.map(\.trackID)))
                    start(fresh, "Cùng tâm trạng, bài mới")
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 190)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func replay(_ list: [SessionItem], _ title: String) {
        start(list.compactMap { model.track($0.trackID) }, title)
    }

    private func start(_ tracks: [Track], _ title: String) {
        model.cur = session.start
        model.timeSlot = session.timeSlot
        model.mode = session.mode
        model.confidence = 1
        model.startPlan(tracks, title: title)
    }
}

struct SupportView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            AppBackground(va: VA(-0.3, -0.3)).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Mình lo\ncho bạn").font(.pop(34, .heavy, relativeTo: .largeTitle))
                    Text("Nghe như bạn đang trải qua một lúc rất nặng nề. Bạn không phải một mình, và nói chuyện với một người thật có thể giúp ích ngay lúc này.")
                        .font(.pop(16))
                    ForEach(SupportResources.vietnam) { line in
                        if let url = URL(string: "tel:\(line.phone)") {
                            Link(destination: url) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(line.name) · \(line.display)").font(.pop(16, .bold))
                                    Text(line.hours).font(.pop(12)).foregroundStyle(.white.opacity(0.75))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .ledGlass(radius: 20, tint: .pink)
                            }
                        }
                    }
                    Text("Hãy nhắn hoặc gọi cho một người thân tin cậy ở gần bạn. Số điện thoại và giờ hoạt động cần được kiểm tra lại trước khi phát hành.")
                        .font(.pop(12)).foregroundStyle(.secondary)
                    PopButton(title: "Mình ổn, tiếp tục", prominent: false) { model.showSupport = false }
                }
                .padding(24)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
        }
    }
}
