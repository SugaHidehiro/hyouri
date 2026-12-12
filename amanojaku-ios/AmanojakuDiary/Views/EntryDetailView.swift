import AmanojakuCore
import SwiftData
import SwiftUI

struct EntryDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(DiaryService.self) private var diaryService
    @Environment(AppRouter.self) private var router
    private let entries: [Entry]
    private let initialEntryID: UUID
    private let autoOpen: Bool
    private let didHandleAutoOpen: () -> Void
    private let today: (Date) -> Entry?
    private let talkAboutToday: () -> Void

    private enum Reading: String, Identifiable {
        case original = "書いた日記"
        case reversed = "裏返った日記"

        var id: Self { self }
    }

    @State private var selectedEntryID: UUID
    @State private var now = Date.now
    @State private var showingEditor = false
    @State private var showingDeleteConfirmation = false
    @State private var errorMessage: String?
    @State private var reading: Reading?
    @State private var sharing = false
    @State private var showingOpeningOriginal = false
    @State private var turnAngle = 0.0
    @State private var openingEntryID: UUID?
    @State private var openingPulse = 0
    @State private var shakePulse = 0
    @State private var landPulse = 0
    @State private var landScale = 1.0
    @State private var turnTask: Task<Void, Never>?

    init(
        entries: [Entry],
        initialEntryID: UUID,
        autoOpen: Bool,
        didHandleAutoOpen: @escaping () -> Void,
        today: @escaping (Date) -> Entry?,
        talkAboutToday: @escaping () -> Void
    ) {
        self.entries = entries
        self.initialEntryID = initialEntryID
        self.autoOpen = autoOpen
        self.didHandleAutoOpen = didHandleAutoOpen
        self.today = today
        self.talkAboutToday = talkAboutToday
        _selectedEntryID = State(initialValue: initialEntryID)
    }

    private var selectedEntry: Entry? {
        entries.first { $0.id == selectedEntryID }
    }

    private var needsStatusClock: Bool {
        guard let entry = selectedEntry, entry.replyState != .skipped else { return false }
        return entry.isSealed(at: now) || entry.replyState == .generating
    }

    private func openedReply(for entry: Entry) -> ReplyPayload? {
        guard entry.status(at: now) == .read, let reply = entry.reply, !reply.skipped else { return nil }
        return reply
    }

    private func dateHeading(for entry: Entry) -> some View {
        Text(entry.day.formatted(.dateTime.month().day()))
            .font(DiaryDesign.displayFont(.largeTitle, typeSize: typeSize))
            .accessibilityAddTraits(.isHeader)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let reduceMotion = reduceMotion
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        detailPage(for: entry, at: index)
                            .containerRelativeFrame(.horizontal)
                            .visualEffect { content, proxy in
                                // 紙を重ねた束として見せる。新しい日の紙ほど上にある。
                                // 左へ送られる紙はその場にほぼ残って少し沈み、上の紙が滑ってくる。
                                // 位置は毎フレームの実際の座標から決める（scrollTransition の phase は
                                // 別に補間され、下の紙が一瞬逆向きに動いて見えたため）。
                                let minX = proxy.frame(in: .scrollView(axis: .horizontal)).minX
                                let under = reduceMotion ? 0 : max(-1, min(0, minX / max(1, width)))
                                return content
                                    .offset(x: -under * width * 0.8)
                                    .brightness(under * 0.08)
                                    .opacity(reduceMotion ? 1 - min(1, abs(minX) / max(1, width)) * 0.5 : 1)
                            }
                            .zIndex(Double(index))
                            .accessibilityHidden(entry.id != selectedEntryID)
                            .id(entry.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: Binding(
                get: { selectedEntryID },
                set: { if let id = $0 { selectedEntryID = id } }
            ))
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let entry = selectedEntry {
                    diaryMenu(for: entry)
                }
            }
        }
        .onChange(of: showingEditor || sharing || reading != nil) { _, shown in router.showingDetailSheet = shown }
        .sheet(isPresented: $showingEditor) {
            if let entry = selectedEntry {
                EntryEditorView(entry: entry, startRecording: false)
            }
        }
        .sheet(isPresented: $sharing) {
            if let entry = selectedEntry, let reply = openedReply(for: entry) {
                ShareCardSheet(source: entry.text, reversed: reply.diary)
            }
        }
        .sheet(item: $reading) { reading in
            if let entry = selectedEntry {
                readingSheet(reading, for: entry)
                    .presentationDetents([.large])
            }
        }
        .confirmationDialog("この日記を消しますか？", isPresented: $showingDeleteConfirmation) {
            if let entry = selectedEntry {
                Button("日記を消す", role: .destructive) { deleteEntry(entry) }
            }
        }
        .alert("操作できませんでした", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("閉じる", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "もう一度お試しください")
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: openingPulse)
        .sensoryFeedback(.selection, trigger: selectedEntryID)
        .sensoryFeedback(.impact(weight: .light), trigger: shakePulse)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: landPulse)
        .task(id: autoOpen) {
            guard autoOpen else { return }
            selectedEntryID = initialEntryID
            // 詳細への遷移が終わってから開封の演出を始める。
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 50 : 320))
            guard !Task.isCancelled else { return }
            now = .now
            autoOpenIfReady()
        }
        .onChange(of: selectedEntryID) { previousID, _ in
            now = .now
            if autoOpen, previousID == initialEntryID { didHandleAutoOpen() }
            resetTurn()
        }
        .onChange(of: selectedEntry?.replyState) { _, _ in
            now = .now
            autoOpenIfReady()
        }
        .onChange(of: selectedEntry?.openAt) { _, _ in
            now = .now
            autoOpenIfReady()
        }
        .onChange(of: selectedEntry?.openedAt) { _, timestamp in
            if timestamp == nil { resetTurn() }
        }
        .onDisappear { resetTurn() }
        .task(id: needsStatusClock) {
            while needsStatusClock {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                now = .now
                autoOpenIfReady()
            }
        }
    }

    private func detailPage(for entry: Entry, at index: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // 過去・今・未来の順に並べる。矢印は日付の両脇に置き、日付は中央に。
                HStack(alignment: .center, spacing: 0) {
                    pageButton(to: index > entries.startIndex ? entries[index - 1] : nil, isPrevious: true)
                    Spacer(minLength: 4)
                    dateHeading(for: entry)
                        .accessibilityIdentifier("diary-date-heading")
                    Spacer(minLength: 4)
                    pageButton(to: index + 1 < entries.endIndex ? entries[index + 1] : nil, isPrevious: false)
                }
                .padding(.horizontal, -12)
                deliveryStatus(for: entry)
                if DiarySafety.check(DiaryMarkup.plainText(entry.text)) == .crisis {
                    SupportLines()
                }
                DiaryPhotoStrip(photos: entry.photos)
                diaryPage(for: entry)
                todayPrompt(for: entry)
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        // 重なったときに一枚の紙に見えるよう、ページごとに地を敷く。
        // 影は付けない（止まっているときも隣の紙の影が画面の右端に出てしまうため）。
        // 奥行きは、下になった紙が沈んで暗くなることで出す。
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    /// 日付の両脇に置く控えめな前後送り（カレンダーの月送りと同じ部品）。
    private func pageButton(to entry: Entry?, isPrevious: Bool) -> some View {
        PageChevron(
            isPrevious: isPrevious,
            label: isPrevious ? "前の日記" : "次の日記",
            value: entry?.day.formatted(.dateTime.month().day()) ?? "",
            action: entry.map { entry in
                { withAnimation(DiaryDesign.pageTurn(reduce: reduceMotion)) { selectedEntryID = entry.id } }
            }
        )
        .accessibilityIdentifier(isPrevious ? "diary-previous-day" : "diary-next-day")
    }

    private func diaryMenu(for entry: Entry) -> some View {
        Menu {
            if openedReply(for: entry) != nil {
                Button("書いた日記だけを読む") { reading = .original }
                Button("裏返った日記だけを読む") { reading = .reversed }
                Button("一文を送る", systemImage: "square.and.arrow.up") { sharing = true }
            }
            Button("日記を直す", systemImage: "pencil") {
                showingEditor = true
            }
            if entry.sealedAt != nil, entry.replyState != .skipped, entry.replyState != .kept {
                Button("裏返し直す", systemImage: "arrow.clockwise") { retry(entry) }
                    .disabled(entry.replyState == .generating)
            }
            Button("日記を消す", systemImage: "trash", role: .destructive) {
                showingDeleteConfirmation = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("日記の操作")
        .disabled(entry.id == openingEntryID)
    }

    @ViewBuilder
    private func deliveryStatus(for entry: Entry) -> some View {
        let isOpening = entry.id == openingEntryID
        let status = entry.status(at: now)
        if entry.replyState == .generating || status == .generating {
            VStack(alignment: .leading, spacing: 8) {
                GeneratingStatus()
                if status == .sealed, let openAt = entry.openAt {
                    DeliveryTime(openAt: openAt, now: now, inDetail: true, isSupplement: true)
                }
            }
        } else if status == .sealed, let openAt = entry.openAt {
            DeliveryTime(openAt: openAt, now: now, inDetail: true)
        } else if (status == .delivered || isOpening), entry.reply?.skipped == false {
            DeliveryHero(date: nil, opening: isOpening, openingPulse: isOpening ? openingPulse : 0) {
                openDiary(entry)
            }
            .padding(.bottom, 16)
        } else if entry.replyState == .kept {
            statusBand("book.closed") {
                Text("裏返さずに保存した日記です").font(.headline)
            }
        } else if entry.replyState == .skipped {
            statusBand("moon.zzz") {
                Text("裏返さずに、そのまま残しました").font(.headline)
                if let note = entry.reply?.note, !note.isEmpty { Text(note) }
            }
        } else if status != .read {
            statusBand(status.icon) {
                Text(status.label).font(.headline)
                if status == .failed {
                    if let error = entry.replyError {
                        Text(DiaryService.displayedReplyError(error)).foregroundStyle(.secondary)
                    }
                    Button { retry(entry) } label: {
                        Text("裏返し直す").frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func statusBand<Content: View>(
        _ icon: String, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func diaryPage(for entry: Entry) -> some View {
        let isOpening = entry.id == openingEntryID
        let comparison = isOpening && showingOpeningOriginal ? nil : openedReply(for: entry)
        return VStack(alignment: .leading, spacing: 14) {
            if let reply = comparison {
                diaryBody(
                    DiaryMarkupText(source: entry.text, reversed: reply.diary, mode: .comparison, reveal: isOpening),
                    id: "diary-comparison"
                )
                .accessibilityLabel(Text(verbatim: reply.diary))
            } else {
                Text("あなたが書いた日記")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                originalBody(entry.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(comparison != nil)
        .transition(reduceMotion ? .opacity : .identity)
        .keyframeAnimator(initialValue: 0.0, trigger: isOpening ? shakePulse : 0) { content, shake in
            // 封が切れそうに震える。
            content
                .offset(x: shake * 2)
                .rotationEffect(.degrees(shake * 0.8))
        } keyframes: { _ in
            KeyframeTrack(\.self) {
                LinearKeyframe(1, duration: 0.04)
                LinearKeyframe(-1, duration: 0.06)
                LinearKeyframe(0.8, duration: 0.06)
                LinearKeyframe(-0.6, duration: 0.06)
                LinearKeyframe(0.3, duration: 0.05)
                LinearKeyframe(0, duration: 0.05)
            }
        }
        .rotation3DEffect(
            .degrees(isOpening ? turnAngle : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45
        )
        .shadow(
            color: .black.opacity(isOpening ? 0.18 * sin(turnAngle * .pi / 180) : 0),
            radius: 18, x: 0, y: 10
        )
        .scaleEffect(isOpening ? landScale : 1)
    }

    private func readingSheet(_ page: Reading, for entry: Entry) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    dateHeading(for: entry)
                    if page == .original {
                        DiaryPhotoStrip(photos: entry.photos)
                        originalBody(entry.text)
                    } else if let reply = openedReply(for: entry) {
                        diaryBody(
                            DiaryMarkupText(source: entry.text, reversed: reply.diary, mode: .reversed),
                            id: "reversed-diary"
                        )
                    }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .navigationTitle(page.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { reading = nil }
                }
            }
        }
    }

    @ViewBuilder
    private func todayPrompt(for entry: Entry) -> some View {
        // 読み終えた流れで今日を話せるよう、いちばん新しく届いた日記（ふつうは昨日）の下にだけ出す。
        // 過去の日を読み返しているときは出さない（どの日にも同じボタンが並び、読み返しの邪魔になるため）。
        let todayEntry = today(now)
        let todayDay = DiaryLogic.diaryDay(for: now)
        let latestPast = entries.last { $0.day < todayDay && $0.sealedAt != nil }
        if entry.id != openingEntryID, openedReply(for: entry) != nil, entry.id == latestPast?.id,
           todayEntry?.sealedAt == nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("読んだ流れで、今日のことも")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TalkAboutTodayButton(hasDraft: todayEntry != nil, action: talkAboutToday)
                    .accessibilityIdentifier("talk-today-from-detail")
            }
            .padding(.top, 8)
        }
    }

    private func originalBody(_ text: String) -> some View {
        diaryBody(DiaryMarkupText(source: text), id: "original-diary")
    }

    private func diaryBody(_ content: some View, id: String) -> some View {
        content
            .diaryBodyTypography(.title3)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier(id)
    }

    private func autoOpenIfReady() {
        guard autoOpen, selectedEntryID == initialEntryID, let entry = selectedEntry,
              !entry.isSealed(at: now) else { return }
        if entry.openedAt != nil || entry.replyState == .skipped {
            didHandleAutoOpen()
        } else if entry.status(at: now) == .delivered {
            didHandleAutoOpen()
            openDiary(entry)
        }
    }

    private func openDiary(_ entry: Entry) {
        guard selectedEntryID == entry.id, openingEntryID == nil, entry.reply?.skipped == false else { return }
        do {
            showingOpeningOriginal = true
            openingEntryID = entry.id
            try diaryService.markOpened(entry, in: modelContext)
            if !reduceMotion { shakePulse += 1 }
            turnTask = Task {
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(320)) }
                guard !Task.isCancelled else { return }
                openingPulse += 1
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 560))
                guard !Task.isCancelled else { return }
                await revealComparison()
                guard !Task.isCancelled else { return }
                withAnimation(DiaryDesign.fade) { openingEntryID = nil }
                turnTask = nil
            }
        } catch {
            resetTurn()
            errorMessage = error.localizedDescription
        }
    }

    private func revealComparison() async {
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.28)) { showingOpeningOriginal = false }
            try? await Task.sleep(for: .milliseconds(280))
        } else {
            let half = 0.24
            withAnimation(.easeIn(duration: half)) { turnAngle = 90 }
            try? await Task.sleep(for: .seconds(half))
            guard !Task.isCancelled else { return }
            showingOpeningOriginal = false
            withAnimation(.easeOut(duration: half)) { turnAngle = 0 }
            try? await Task.sleep(for: .seconds(half))
            guard !Task.isCancelled else { return }
            // 着地：わずかに沈んで戻る。
            landPulse += 1
            withAnimation(.easeOut(duration: 0.08)) { landScale = 0.97 }
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) { landScale = 1 }
        }
    }

    private func resetTurn() {
        turnTask?.cancel()
        turnTask = nil
        openingEntryID = nil
        showingOpeningOriginal = false
        turnAngle = 0
        landScale = 1
    }

    private func retry(_ entry: Entry) {
        do {
            try diaryService.retry(entry, in: modelContext)
            resetTurn()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteEntry(_ entry: Entry) {
        do {
            try diaryService.delete(entry, in: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}


struct DeliveryTime: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let openAt: Date
    let now: Date
    let inDetail: Bool
    var isSupplement = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let display = DiaryDesign.displayFont(isSupplement ? .subheadline : .title3, typeSize: typeSize)
            let time = Text("\(dayLabel) \(Text(clock).font(display))")
            Text(inDetail ? "\(time) に裏返って届きます" : "\(time) に届きます")
                .font(isSupplement ? .subheadline : .title3.weight(.semibold))
                .foregroundStyle(isSupplement ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("delivery-time")
            remaining
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var dayLabel: Text {
        let calendar = Calendar.current
        if calendar.isDate(openAt, inSameDayAs: now) { return Text("今日") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(openAt, inSameDayAs: tomorrow) { return Text("明日") }
        return Text(openAt.formatted(.dateTime.month().day()))
            .font(DiaryDesign.displayFont(isSupplement ? .subheadline : .title3, typeSize: typeSize))
    }

    private var clock: String {
        let time = Calendar.current.dateComponents([.hour, .minute], from: openAt)
        return String(format: "%d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    private var remaining: Text {
        let minutes = max(0, Int(openAt.timeIntervalSince(now) / 60))
        let display = DiaryDesign.displayFont(.subheadline, typeSize: typeSize)
        if minutes == 0 { return Text("あと \(Text("1").font(display))分未満") }
        let minute = Text(String(minutes % 60)).font(display)
        if minutes < 60 { return Text("あと \(minute)分") }
        let hour = Text(String(minutes / 60)).font(display)
        return Text("あと \(hour)時間\(minute)分")
    }
}

private struct DiaryPhotoStrip: View {
    let photos: [Data]
    @State private var selected: SelectedPhoto?

    private struct SelectedPhoto: Identifiable {
        let id: Int
        let data: Data
    }

    var body: some View {
        if !photos.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(photos.indices, id: \.self) { index in
                        Button {
                            selected = SelectedPhoto(id: index, data: photos[index])
                        } label: {
                            DiaryPhotoThumbnail(data: photos[index], size: 72)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("写真\(index + 1)を表示")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .fullScreenCover(item: $selected) { photo in
                NavigationStack {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        if let image = UIImage(data: photo.data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .accessibilityLabel("写真\(photo.id + 1)")
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { selected = nil }
                        }
                    }
                    .preferredColorScheme(.dark)
                }
            }
        }
    }
}
