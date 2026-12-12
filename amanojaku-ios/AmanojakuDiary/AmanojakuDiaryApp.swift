import SwiftData
import SwiftUI
import UIKit
#if DEBUG
import AmanojakuCore
import WidgetKit
#endif

@main
@MainActor
struct AmanojakuDiaryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var router: AppRouter
    @State private var service: DiaryService
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer?

    init() {
        #if DEBUG
        DiaryDesign.verifyFonts()
        DemoLaunch.writeWidgetState()
        #endif
        let router = AppRouter.shared
        _router = State(initialValue: router)
        _service = State(initialValue: DiaryService(router: router))
        container = try? Self.makeContainer()
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                RootView()
                    .tint(.primary)
                    #if DEBUG
                    .preferredColorScheme(DemoLaunch.appearance)
                    #endif
                    .environment(router)
                    .environment(service)
                    .modelContainer(container)
                    .task(id: scenePhase) {
                        #if DEBUG
                        guard !DemoLaunch.enabled else { return }
                        #endif
                        if scenePhase == .active {
                            await service.becameActive(in: container.mainContext)
                        }
                    }
                    .onChange(of: scenePhase) { _, phase in
                        #if DEBUG
                        guard !DemoLaunch.enabled, !DemoLaunch.emptyStore else { return }
                        #endif
                        if phase == .background { service.scheduleRefresh(in: container.mainContext) }
                    }
            } else {
                ContentUnavailableView(
                    "日記を読み込めません", systemImage: "exclamationmark.folder",
                    description: Text("空き容量を確認して、アプリを開き直してください。")
                )
            }
        }
        .backgroundTask(.appRefresh(DiaryService.refreshIdentifier)) { @MainActor in
            #if DEBUG
            guard !DemoLaunch.enabled, !DemoLaunch.emptyStore else { return }
            #endif
            if let container { await service.refresh(in: container.mainContext) }
        }
    }

    private static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if DemoLaunch.enabled || DemoLaunch.emptyStore { return try DemoLaunch.makeContainer() }
        #endif
        let schema = Schema([Entry.self])
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        var directory = support.appending(path: "AmanojakuDiary", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 日記は iCloud バックアップに含める（機種変更で消えないように）。以前の版で外していたフォルダも戻す。
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try directory.setResourceValues(values)

        let configuration = ModelConfiguration(
            schema: schema, url: directory.appending(path: "Diary.store"), cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

#if DEBUG
@MainActor
enum DemoLaunch {
    enum Screen: String {
        case home, calendar, editor, sealed, generating, delivered, opened, settings, onboarding
    }

    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static let enabled = (arguments["AMJDemo"] as? String)?.uppercased() == "YES"
    static let emptyStore = (arguments["AMJEmptyStore"] as? String)?.uppercased() == "YES"
    static let mockGemini = enabled && (arguments["AMJMockGemini"] as? String)?.uppercased() == "YES"
    static let screen = (arguments["AMJScreen"] as? String).flatMap(Screen.init(rawValue:))

    /// 画面撮影用：-AMJWidget waiting|delivered|talk でウィジェットの状態を書き、読み直させる。
    static func writeWidgetState() {
        guard let value = arguments["AMJWidget"] as? String, let shared = TodayWidgetState.sharedDefaults else { return }
        let delivery = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now.addingTimeInterval(86_400)) ?? .now
        let state: TodayWidgetState = switch value {
        case "waiting": .waiting(delivery: delivery, diaryID: UUID(), replyReady: true)
        case "delivered": .delivered(delivery: .now.addingTimeInterval(-60), diaryID: UUID())
        default: .talk
        }
        if let data = try? JSONEncoder().encode(state) { shared.set(data, forKey: TodayWidgetState.defaultsKey) }
        WidgetCenter.shared.reloadAllTimelines()
    }
    private static let todayState = arguments["AMJToday"] as? String

    static let mockReply = ReplyPayload(
        skipped: false, note: "",
        items: [
            Remark(quote: "発表の資料を褒められた。", mood: .positive, reply: "これは素直に喜んでいい。ただ、気が大きくなって何か引き受けるのは、一晩寝てからにする。"),
            Remark(quote: "夕飯の卵焼きは焦がした。", mood: .negative, reply: "やってしまった。同じ場面が来たら、今度は少し早く気づけると思う。")
        ],
        diary: "発表の資料を褒められた。これは素直に喜んでいい。ただ、気が大きくなって何か引き受けるのは、一晩寝てからにする。昼は限定のプリンが買えた。帰りのバスを逃した。夕飯の卵焼きは焦がした。やってしまった。同じ場面が来たら、今度は少し早く気づけると思う。"
    )

    static let appearance: ColorScheme? = switch arguments["AMJAppearance"] as? String {
    case "dark": .dark
    case "light": .light
    default: nil
    }

    /// 画面確認用の写真の代わり（グラデーション）。
    static func demoPhoto(hue: CGFloat) -> Data {
        let size = CGSize(width: 800, height: 600)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [UIColor(hue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).cgColor,
                          UIColor(hue: hue + 0.05, saturation: 0.6, brightness: 0.6, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
        return image.jpegData(compressionQuality: 0.8) ?? Data()
    }

    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([Entry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        if emptyStore { return container }
        let now = Date.now
        let calendar = Calendar.current
        let today = DiaryLogic.diaryDay(for: now, calendar: calendar)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let nextOpening = DiaryLogic.nextOpeningTime(
            savedAt: max(now, nextDay.addingTimeInterval(-1)), hour: DiaryService.defaultOpeningHour,
            minute: 0, calendar: calendar
        )
        if screen == .generating {
            let entry = Entry(day: today, text: "朝、いつものパン屋で焼きたての食パンが買えた。")
            entry.sealedAt = now
            entry.openAt = nextOpening
            entry.replyState = .generating
            container.mainContext.insert(entry)
            try container.mainContext.save()
            return container
        }
        if mockGemini { return container }
        let encoder = JSONEncoder()

        func insert(daysAgo: Int, text: String, reply: ReplyPayload, opened: Bool = false, photos: [Data] = []) throws {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            let entry = Entry(day: day, text: text)
            try entry.setPhotos(photos)
            let writtenAt = daysAgo == 0 ? now : day.addingTimeInterval(18 * 3600)
            let openAt = daysAgo == 0 ? nextOpening : day.addingTimeInterval(20 * 3600)
            entry.createdAt = writtenAt
            entry.updatedAt = writtenAt
            entry.sealedAt = writtenAt
            entry.openAt = openAt
            entry.openedAt = opened ? day.addingTimeInterval(21 * 3600) : nil
            entry.replyState = reply.skipped ? .skipped : .ready
            entry.replyData = try encoder.encode(reply)
            container.mainContext.insert(entry)
        }

        func payload(_ diary: String, _ items: Remark...) -> ReplyPayload {
            ReplyPayload(skipped: false, note: "", items: items, diary: diary)
        }

        if todayState == "draft" {
            container.mainContext.insert(Entry(day: today, text: "21時、駅で友達に会った。"))
        } else if todayState != "empty" {
            try insert(
                daysAgo: 0, text: "朝、いつものパン屋で焼きたての食パンが買えた。帰りは雪が降って、靴下まで濡れた。",
                reply: payload(
                    "朝、いつものパン屋で焼きたての食パンが買えた。おいしそうだからこそ、昼の分まで食べないようにしよう。帰りは雪が降って、靴下まで濡れた。家に帰って乾いた靴下に替えたら、いつもよりほっとできそうだ。",
                    Remark(quote: "焼きたての食パンが買えた", mood: .positive, reply: "焼きたてに当たったか。朝から食べすぎて昼飯が入らなくなるなよ。"),
                    Remark(quote: "靴下まで濡れた", mood: .negative, reply: "靴下までいったか。今日はもう乾いたやつに替えて休め。")
                )
            )
        }
        try insert(
            daysAgo: 1,
            text: "発表の資料を褒められた。昼は限定のプリンが買えた。帰りのバスを逃した。夕飯の卵焼きは焦がした。",
            reply: mockReply,
            opened: screen == .opened
        )
        try insert(daysAgo: 3, text: "# 図書館\n読みたかった本が**やっと**見つかった。\n- 3階の奥の棚にあった\n> 返すまでに一章は読む", reply: payload(
            "図書館\n読みたかった本がやっと見つかった。見つけただけで満足しないようにしたい。\n3階の奥の棚にあった\n返すまでに一章は読む",
            Remark(quote: "読みたかった本がやっと見つかった", mood: .positive, reply: "見つけたところで満足するなよ。返す前に一章は読んどけ。")
        ), opened: true, photos: [demoPhoto(hue: 0.08), demoPhoto(hue: 0.58)])
        try insert(daysAgo: 5, text: "洗濯したシャツを雨で濡らした。", reply: payload(
            "洗濯したシャツを雨で濡らした。家で干し直せば済むし、着る前でよかった。",
            Remark(quote: "シャツを雨で濡らした", mood: .negative, reply: "洗い直すほどじゃないだろ。今日は部屋に干しとけ。")
        ), opened: true)
        try insert(daysAgo: 7, text: "祖父が亡くなった。まだ何を書いたらいいか分からない。", reply: ReplyPayload(
            skipped: true, note: "今は、言葉にならないままでも大丈夫だよ。", items: [], diary: ""
        ), opened: true)
        try insert(daysAgo: 10, text: "友達と久しぶりに公園を一周した。楽しかった。", reply: payload(
            "友達と久しぶりに公園を一周した。楽しかったから、また間が空く前に今度は自分から誘ってみよう。",
            Remark(quote: "友達と久しぶりに公園を一周した", mood: .positive, reply: "楽しかったなら次は自分から誘えよ。また久しぶりになる前にな。")
        ), opened: true)
        try insert(daysAgo: 13, text: "ノートを家に忘れた。", reply: payload(
            "ノートを家に忘れた。なくしたわけじゃないし、帰ったらかばんのそばに置こう。",
            Remark(quote: "ノートを家に忘れた", mood: .negative, reply: "家にあるならなくしてないだろ。帰ったら鞄のそばに置いとけ。")
        ), opened: true)
        try container.mainContext.save()
        return container
    }
}
#endif
