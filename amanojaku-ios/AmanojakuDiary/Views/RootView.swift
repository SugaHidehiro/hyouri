import AmanojakuCore
import SwiftUI
import SwiftData
import UIKit

struct RootView: View {
    @Environment(DiaryService.self) private var diaryService
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Entry.day, order: .reverse) private var entries: [Entry]
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    @Namespace private var diaryNamespace
    @State private var path: [UUID] = []
    @State private var autoOpenEntryID: UUID?
    @State private var heroEntryID: UUID?
    @State private var showingEditor = false
    @State private var startRecording = false
    @State private var recordingRequest: UUID?
    @State private var showingSettings = false
    @State private var showingOnboarding = false
    @State private var showingNotificationSettings = false
    @State private var showingGeminiConsent = false
    @State private var displayMode: DisplayMode = .list
    @State private var calendarMonth = Calendar.current.startOfMonth(for: DiaryLogic.diaryDay(for: .now))
    @State private var todayGlow = 0
    #if DEBUG
    @State private var didApplyDemoScreen = false
    @State private var demoDetailID: UUID?
    #endif

    private enum DisplayMode {
        case list, calendar
    }

    private struct MonthGroup: Identifiable {
        let month: Date
        let entries: [Entry]
        var id: Date { month }
    }

    private var today: Entry? {
        today(at: .now)
    }

    private func today(at date: Date) -> Entry? {
        let day = DiaryLogic.diaryDay(for: date)
        return entries.first { Calendar.current.isDate($0.day, inSameDayAs: day) }
    }

    private var shouldShowOnboarding: Bool {
        #if DEBUG
        if DemoLaunch.enabled || DemoLaunch.screen != nil { return false }
        #endif
        return !hasCompletedOnboarding
    }

    private var canOfferGeminiConsent: Bool {
        scenePhase == .active && path.isEmpty && router.route == nil && !shouldShowOnboarding
            && !showingEditor && !showingSettings && !showingOnboarding && !showingNotificationSettings
            && diaryService.needsGeminiConsentOnHome
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    // 題はロゴの文字組みをそのまま使う（システムの大見出しだと、アイコンやロゴと別の名前に見えた）。
                    Image("Wordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 40)
                        .padding(.leading, -2)
                        .accessibilityLabel("hyouri")
                        .accessibilityAddTraits(.isHeader)
                    TimelineView(.periodic(from: .now, by: 15)) { timeline in
                        VStack(alignment: .leading, spacing: 28) {
                            deliveryHero(at: timeline.date)
                            todaySection
                        }
                    }

                    if displayMode == .list {
                        monthlyList
                    } else {
                        TimelineView(.periodic(from: .now, by: 15)) { timeline in
                            calendarView(at: timeline.date)
                        }
                        .task {
                            // カレンダーを出したとき、今日の輪を一度だけ光らせる。
                            try? await Task.sleep(for: .milliseconds(350))
                            todayGlow += 1
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .navigationTitle("hyouri")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        displayMode = displayMode == .list ? .calendar : .list
                    } label: {
                        Image(systemName: displayMode == .list ? "calendar" : "list.bullet")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(displayMode == .list ? "カレンダーで表示" : "一覧で表示")
                }
                // 表示の切り替えと設定は別の操作なので、ガラスの面を分ける（iOS 26 のツールバーの作法）。
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("設定")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if today?.sealedAt == nil {
                    TalkAboutTodayButton(hasDraft: today != nil) {
                        editToday(record: true)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let entry = entries.first(where: { $0.id == id }) {
                    if shouldSkipZoom(to: id) {
                        detailView(for: entry)
                    } else {
                        detailView(for: entry)
                            .navigationTransition(.zoom(sourceID: id, in: diaryNamespace))
                    }
                } else {
                    ContentUnavailableView("日記が見つかりません", systemImage: "book.closed")
                }
            }
            .sheet(isPresented: $showingEditor, onDismiss: openRoutedEntry) {
                EntryEditorView(entry: today, startRecording: startRecording, recordingRequest: recordingRequest)
            }
            .sheet(isPresented: $showingSettings, onDismiss: {
                openRoutedEntry()
                handleTalkRequest()
            }) {
                SettingsView()
            }
            .fullScreenCover(isPresented: $showingOnboarding, onDismiss: {
                openRoutedEntry()
                handleTalkRequest()
            }) {
                OnboardingView {
                    #if DEBUG
                    if shouldShowOnboarding {
                        hasCompletedOnboarding = true
                    }
                    #else
                    hasCompletedOnboarding = true
                    #endif
                    showingOnboarding = false
                }
            }
            .alert("通知を受け取れません", isPresented: $showingNotificationSettings) {
                Button("設定を開く") {
                    guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                Button("あとで", role: .cancel) {}
            } message: {
                Text("裏返った日記が届いたことを知るには、設定で通知を許可してください。")
            }
            .alert(DiaryService.geminiConsentTitle, isPresented: $showingGeminiConsent) {
                Button("同意して使う") { diaryService.acceptGeminiConsent(in: modelContext) }
                Button("送らずに、このiPhoneの中で裏返す", role: .cancel) { diaryService.declineGeminiConsent(in: modelContext) }
            } message: {
                Text(DiaryService.geminiConsentMessage)
            }
            .task(id: canOfferGeminiConsent) {
                guard canOfferGeminiConsent else { return }
                diaryService.offeredGeminiConsent = true
                showingGeminiConsent = true
            }
            .onAppear {
                #if DEBUG
                if DemoLaunch.enabled || DemoLaunch.screen != nil {
                    applyDemoScreen()
                    return
                }
                #endif
                showingOnboarding = shouldShowOnboarding
                openRoutedEntry()
            }
            .onChange(of: router.talkRequested, initial: true) { _, _ in handleTalkRequest() }
            .onChange(of: router.route) { _, _ in openRoutedEntry() }
            .onChange(of: router.showingDetailSheet) { _, _ in
                openRoutedEntry()
                handleTalkRequest()
            }
            .onChange(of: path) { _, current in
                if current.last != autoOpenEntryID { autoOpenEntryID = nil }
                if current.last != heroEntryID { heroEntryID = nil }
            }
            .onChange(of: entries.map(\.id)) { _, _ in openRoutedEntry() }
            .onChange(of: diaryService.notificationsDenied) { _, denied in
                showingNotificationSettings = denied
            }
            .onChange(of: hasCompletedOnboarding) { _, _ in
                if shouldShowOnboarding && !showingSettings { showingOnboarding = true }
            }
            .onChange(of: showingSettings) { _, showing in
                if !showing && shouldShowOnboarding { showingOnboarding = true }
            }
        }
        .onOpenURL(perform: handleURL)
    }

    private func shouldSkipZoom(to id: UUID) -> Bool {
        #if DEBUG
        if id == demoDetailID { return true }
        #endif
        return reduceMotion || id == heroEntryID
    }

    private func detailView(for entry: Entry) -> EntryDetailView {
        EntryDetailView(
            entries: Array(entries.reversed()),
            initialEntryID: entry.id,
            autoOpen: autoOpenEntryID == entry.id,
            didHandleAutoOpen: { autoOpenEntryID = nil },
            today: today(at:),
            talkAboutToday: { editToday(record: true) }
        )
    }

    #if DEBUG
    private func applyDemoScreen() {
        guard !didApplyDemoScreen else { return }
        didApplyDemoScreen = true
        switch DemoLaunch.screen ?? .home {
        case .home, .generating: break
        case .calendar: displayMode = .calendar
        case .editor: editToday(record: false)
        case .sealed:
            if let today { showDemoDetail(today) }
        case .delivered, .opened:
            if let previousDay = entries.first(where: { $0.day < DiaryLogic.diaryDay(for: .now) }) {
                showDemoDetail(previousDay)
            }
        case .settings: showingSettings = true
        case .onboarding: showingOnboarding = true
        }
    }

    private func showDemoDetail(_ entry: Entry) {
        demoDetailID = entry.id
        path = [entry.id]
    }
    #endif

    @ViewBuilder
    private func deliveryHero(at now: Date) -> some View {
        if let entry = entries.first(where: { $0.status(at: now) == .delivered && $0.reply?.skipped == false }) {
            DeliveryHero(date: entry.day) {
                heroEntryID = entry.id
                autoOpenEntryID = entry.id
                path = [entry.id]
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    @ViewBuilder
    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("今日")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if let today {
                if today.sealedAt == nil {
                    Button { editToday(record: false) } label: {
                        EntryRow(entry: today, isToday: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink(value: today.id) {
                        EntryRow(entry: today, isToday: true)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: today.id, in: diaryNamespace)
                }
            } else {
                Button { editToday(record: false) } label: {
                    Label(emptyTodayMessage, systemImage: "square.and.pencil")
                        .font(.title3.weight(.semibold))
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
        .animation(DiaryDesign.motion(reduce: reduceMotion), value: today?.sealedAt)
    }

    /// 何日か空いたあとに開いたとき、空白を責めずに迎える（連続記録は見せない）。
    private var emptyTodayMessage: String {
        let today = DiaryLogic.diaryDay(for: .now)
        guard let last = entries.first(where: { $0.day < today }),
              let gap = Calendar.current.dateComponents([.day], from: last.day, to: today).day,
              gap >= 3 else { return "今日のことを書く" }
        return "どうせまた来ると思ってた。一言でいいよ"
    }

    private var monthlyList: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(monthGroups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    // 日付は明朝（カレンダーの月の名前と同じ書体）。
                    Text(group.month.formatted(.dateTime.year().month(.wide)))
                        .font(DiaryDesign.displayFont(.title3, typeSize: typeSize))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.entries) { entry in
                        NavigationLink(value: entry.id) {
                            EntryRow(entry: entry, isToday: false)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: entry.id, in: diaryNamespace)
                    }
                }
            }
        }
    }

    private var monthGroups: [MonthGroup] {
        let past = entries.filter { !Calendar.current.isDate($0.day, inSameDayAs: DiaryLogic.diaryDay(for: .now)) }
        let groups = Dictionary(grouping: past) { Calendar.current.startOfMonth(for: $0.day) }
        return groups.keys.sorted(by: >).map { MonthGroup(month: $0, entries: groups[$0] ?? []) }
    }

    private func calendarView(at now: Date) -> some View {
        let calendar = Calendar.current
        let diaryDay = DiaryLogic.diaryDay(for: now, calendar: calendar)
        let todayMonth = calendar.startOfMonth(for: diaryDay)
        return VStack(spacing: 16) {
            // 日記の詳細と同じ並び：前の月・月の名前・次の月。矢印は控えめにし、左右のスワイプでも送れる。
            // 「今日」は別の月を見ているときだけ、月の名前の下に朱のカプセルで出す（押せることが形で分かるように）。
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    PageChevron(isPrevious: true, label: "前の月") {
                        withAnimation(.snappy) { changeMonth(by: -1) }
                    }
                    .accessibilityIdentifier("calendar-previous-month")
                    Spacer(minLength: 4)
                    Text(calendarMonth.formatted(.dateTime.year().month(.wide)))
                        .font(DiaryDesign.displayFont(.title3, typeSize: typeSize))
                        .contentTransition(.numericText())
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    PageChevron(isPrevious: false, label: "次の月") {
                        withAnimation(.snappy) { changeMonth(by: 1) }
                    }
                    .accessibilityIdentifier("calendar-next-month")
                }
                .padding(.horizontal, -12)
                if calendarMonth != todayMonth {
                    Button {
                        withAnimation(.snappy) { calendarMonth = todayMonth }
                        Task {
                            try? await Task.sleep(for: .milliseconds(250))
                            todayGlow += 1
                        }
                    } label: {
                        Label("今日", systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 4)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(DiaryDesign.vermillion)
                    .frame(minHeight: 44)
                    .accessibilityLabel("今日の月に戻る")
                    .accessibilityIdentifier("calendar-return-today")
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: calendarMonth)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<7, id: \.self) { weekday in
                    Text(calendar.veryShortWeekdaySymbols[(weekday + calendar.firstWeekday - 1) % 7])
                        .font(.footnote)
                        .foregroundStyle(DiaryDesign.quietText)
                }
                let days = calendarDays
                ForEach(days.indices, id: \.self) { index in
                    if let date = days[index] {
                        let isToday = calendar.isDate(date, inSameDayAs: diaryDay)
                        let dateLabel = date.formatted(date: .complete, time: .omitted)
                        let label = isToday ? "今日、\(dateLabel)" : dateLabel
                        let shape = RoundedRectangle(cornerRadius: 12)
                        if let entry = entries.first(where: { calendar.isDate($0.day, inSameDayAs: date) }) {
                            let status = entry.status(at: now)
                            NavigationLink(value: entry.id) {
                                VStack(spacing: 2) {
                                    Text(String(calendar.component(.day, from: date)))
                                        .font(DiaryDesign.displayFont(.body, typeSize: typeSize))
                                        .foregroundStyle(isToday ? DiaryDesign.vermillion : Color.primary)
                                    if status != .read {
                                        Image(systemName: status == .delivered ? "circle.fill" : "circle")
                                            .font(.system(size: 6, weight: .bold))
                                            .foregroundStyle(status == .delivered ? DiaryDesign.vermillion : Color.secondary)
                                            .accessibilityHidden(true)
                                    } else if let balance = entry.reply?.moodBalance {
                                        MoodMarks.cellMark(balance)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(.regularMaterial, in: shape)
                                .overlay {
                                    if isToday { TodayRing(trigger: todayGlow) }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(label)の日記")
                            .accessibilityValue(status == .read ? MoodMarks.label(entry.reply?.moodBalance) ?? status.label : status.label)
                            .accessibilityIdentifier(isToday ? "calendar-today" : "calendar-entry")
                            .modifier(CalendarZoomSource(
                                id: entry.id, namespace: diaryNamespace, isToday: isToday
                            ))
                        } else {
                            Text(String(calendar.component(.day, from: date)))
                                .font(Font(DiaryDesign.bodyFont(.body, typeSize: typeSize) as CTFont))
                                .foregroundStyle(isToday ? DiaryDesign.vermillion : Color.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .overlay {
                                    if isToday { TodayRing(trigger: todayGlow) }
                                }
                                .accessibilityLabel(label)
                                .accessibilityIdentifier(isToday ? "calendar-today" : "calendar-day")
                        }
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
            .contentShape(Rectangle())
            // 日記の詳細と同じく、左右のスワイプで月を送る。縦のスクロールを邪魔しないよう、横に大きく動いたときだけ。
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { drag in
                    let dx = drag.translation.width, dy = drag.translation.height
                    guard abs(dx) > 60, abs(dx) > abs(dy) * 1.5 else { return }
                    withAnimation(.snappy) { changeMonth(by: dx < 0 ? 1 : -1) }
                }
            )
        }
    }

    private var calendarDays: [Date?] {
        let calendar = Calendar.current
        guard let range = calendar.range(of: .day, in: .month, for: calendarMonth) else { return [] }
        let offset = (calendar.component(.weekday, from: calendarMonth) - calendar.firstWeekday + 7) % 7
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: calendarMonth) }
        return Array(repeating: nil, count: offset) + dates.map(Optional.some)
    }

    private func changeMonth(by amount: Int) {
        calendarMonth = Calendar.current.date(byAdding: .month, value: amount, to: calendarMonth) ?? calendarMonth
    }

    private func openRoutedEntry() {
        guard !showingEditor, !showingSettings, !showingOnboarding, !router.showingDetailSheet, let route = router.route,
              let entry = entries.first(where: { $0.id == route.entryID }) else { return }
        autoOpenEntryID = route.opensReply ? route.entryID : nil
        heroEntryID = route.entryID
        path = [route.entryID]
        router.route = nil
        if route.opensReply, entry.replyState == .generating || entry.replyState == .failed {
            // アプリを開いているときの通知タップでも生成を再開する。
            Task { await diaryService.becameActive(in: modelContext) }
        }
    }

    private func handleURL(_ url: URL) {
        guard url.scheme == "hyouri" else { return }
        switch url.host {
        case "talk":
            router.talkRequested = true
        case "open":
            guard let entry = diaryService.latestDeliveredDiary(in: entries, at: .now) else { return }
            router.route = .init(entryID: entry.id, opensReply: true)
        case "home":
            router.route = nil
            router.talkRequested = false
            router.showingDetailSheet = false
            showingEditor = false
            showingSettings = false
            path = []
        default:
            break
        }
    }

    private func handleTalkRequest() {
        guard router.talkRequested else { return }
        // 詳細でシートを開いているときは、閉じてから応じる。
        guard !router.showingDetailSheet else { return }
        guard !showingOnboarding, !shouldShowOnboarding else { return }
        if showingSettings {
            showingSettings = false
            return
        }
        router.talkRequested = false
        if showingEditor {
            recordingRequest = UUID()
        } else if let today, today.sealedAt != nil {
            // 今日の日記はもう届くのを待っている。書き直しではなく、その日記を開く。
            autoOpenEntryID = nil
            path = [today.id]
        } else {
            editToday(record: true)
        }
    }

    private func editToday(record: Bool) {
        startRecording = record
        showingEditor = true
    }
}

struct TalkAboutTodayButton: View {
    let hasDraft: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(hasDraft ? "続きを話す" : "今日のことを話す", systemImage: "mic.fill")
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 56)
                .primaryButtonText()
        }
        .buttonStyle(.borderedProminent)
        .tint(.primary)
    }
}

private struct CalendarZoomSource: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    let isToday: Bool

    func body(content: Content) -> some View {
        if isToday {
            content
        } else {
            content.matchedTransitionSource(id: id, in: namespace)
        }
    }
}

private struct EntryRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: Entry
    let isToday: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let status = entry.status(at: timeline.date)
            VStack(alignment: .leading, spacing: isToday ? 12 : 6) {
                if isToday {
                    todayStatus(status, at: timeline.date)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.day.formatted(.dateTime.month().day()))
                            .font(DiaryDesign.displayFont(.headline, typeSize: typeSize))
                        if status == .delivered {
                            Text(status.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DiaryDesign.vermillion)
                                .accessibilityHidden(true)
                        }
                    }
                    if status != .delivered, status != .read {
                        Text(status.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if !entry.text.isEmpty {
                    Text(DiaryMarkup.plainText(entry.text))
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                        .diaryBodyTypography()
                        .foregroundStyle(.primary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)
            .accessibilityValue(status == .delivered ? status.label : "")
        }
    }

    @ViewBuilder
    private func todayStatus(_ status: EntryStatus, at now: Date) -> some View {
        if entry.replyState == .generating || status == .generating {
            GeneratingStatus()
            if status == .sealed, let openAt = entry.openAt {
                DeliveryTime(openAt: openAt, now: now, inDetail: false, isSupplement: true)
            }
        } else if status == .sealed, let openAt = entry.openAt {
            DeliveryTime(openAt: openAt, now: now, inDetail: false)
        } else if status != .read {
            Text(status.label)
                .font(.title3.weight(.semibold))
                .foregroundStyle(status == .delivered ? DiaryDesign.vermillion : Color.primary)
                .accessibilityHidden(status == .delivered)
        }
    }
}

private extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? date
    }
}


/// カレンダーの今日の輪。trigger が変わったときだけ一度光る。
private struct TodayRing: View {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(DiaryDesign.vermillion, lineWidth: 2)
            .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : trigger) { ring, glow in
                ring
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(DiaryDesign.vermillion, lineWidth: 2 + glow * 2)
                            .opacity(glow)
                    }
                    .shadow(color: DiaryDesign.vermillion.opacity(0.5 * glow), radius: 8 * glow)
                    .scaleEffect(1 + glow * 0.06)
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    CubicKeyframe(1, duration: 0.25)
                    CubicKeyframe(0, duration: 0.45)
                }
            }
            .allowsHitTesting(false)
    }
}
