import AmanojakuCore
import BackgroundTasks
import Foundation
import FoundationModels
import Observation
import SwiftData
import UIKit
import WidgetKit

@MainActor @Observable
final class DiaryService {
    static let defaultOpeningHour = 21
    nonisolated static let refreshIdentifier = "local.p2hacks.amanojaku.reply"
    static let geminiConsentTitle = "日記の本文を Google の Gemini に送ります"
    // 無料枠のキーは、入力が製品の改善に使われ、人が読むことがある（Gemini API 追加利用規約）。
    static let geminiConsentMessage = "裏返すときだけ送ります。写真は送りません。無料の APIキーでは、送った日記が Google のサービス改善に使われ、人が読むことがあります。"

    private enum Setting {
        static let level = "level"
        static let hour = "openingHour"
        static let minute = "openingMinute"
        static let model = "geminiModel"
        static let replySource = "replySource"
        static let geminiConsent = "geminiConsent"
        static let migratedEveningDelivery = "migratedEveningDelivery"
    }

    var level: Level { didSet { defaults?.set(level.rawValue, forKey: Setting.level) } }
    var openingHour: Int { didSet { defaults?.set(openingHour, forKey: Setting.hour) } }
    var openingMinute: Int { didSet { defaults?.set(openingMinute, forKey: Setting.minute) } }
    var modelName: String { didSet { defaults?.set(modelName, forKey: Setting.model) } }
    /// 返事を作る場所。日記を外に出さないため、Apple Intelligence が使える端末では端末の中を既定にする。
    /// 使えない端末（iPhone 15 以前など）では Gemini を既定にする。
    var replySource: ReplySource { didSet { defaults?.set(replySource.rawValue, forKey: Setting.replySource) } }
    var geminiConsent: Bool { didSet { defaults?.set(geminiConsent, forKey: Setting.geminiConsent) } }
    var offeredGeminiConsent = false
    /// 前回 Gemini に届かず、端末の中で裏返したときの理由。設定に出す。
    var geminiFallbackReason: String?
    private(set) var models: [GeminiModel] = []
    private(set) var modelsLoading = false
    private(set) var modelsError: String?
    private(set) var notificationsDenied = false
    private(set) var notificationError: String?

    private let defaults: UserDefaults?
    private let gemini = GeminiClient()
    private let notifications = NotificationService()
    private let router: AppRouter
    private let usesLegacyMorningTime: Bool
    private var modelTask: Task<[GeminiModel], Error>?
    private var modelRequestID: UUID?
    private var modelKey: String?
    private var generations: [UUID: Generation] = [:]
    private var deliveries: [UUID: UUID] = [:]
    private var nudgeTask: Task<Void, Never>?
    #if DEBUG
    private var demoEntryIDs: Set<UUID> = [] {
        didSet { defaults?.set(demoEntryIDs.map(\.uuidString), forKey: "demoEntryIDs") }
    }
    private var demos: [UUID: UUID] = [:]
    @ObservationIgnored private var demoAPIKey = ""
    #endif

    private struct Generation {
        let id: UUID
        let task: Task<Void, Never>
        let backgroundTask: UIBackgroundTaskIdentifier
    }

    init(router: AppRouter) {
        self.router = router
        #if DEBUG
        defaults = DemoLaunch.enabled || DemoLaunch.emptyStore ? nil : .standard
        #else
        defaults = .standard
        #endif
        level = defaults?.string(forKey: Setting.level).flatMap(Level.init(rawValue:)) ?? .firm
        let savedHour = defaults?.object(forKey: Setting.hour) as? Int
        let savedMinute = defaults?.object(forKey: Setting.minute) as? Int ?? 0
        let usesLegacyMorningTime = defaults?.bool(forKey: Setting.migratedEveningDelivery) == false
            && (savedHour ?? 7) == 7 && savedMinute == 0
        self.usesLegacyMorningTime = usesLegacyMorningTime
        openingHour = usesLegacyMorningTime ? Self.defaultOpeningHour : (savedHour ?? Self.defaultOpeningHour)
        openingMinute = savedMinute
        modelName = defaults?.string(forKey: Setting.model) ?? ""
        let savedSource = defaults?.string(forKey: Setting.replySource).flatMap(ReplySource.init(rawValue:))
        #if DEBUG
        replySource = DemoLaunch.mockGemini ? .gemini : (savedSource ?? Self.defaultReplySource)
        #else
        replySource = savedSource ?? Self.defaultReplySource
        #endif
        geminiConsent = defaults?.bool(forKey: Setting.geminiConsent) ?? false
        #if DEBUG
        demoEntryIDs = Set((defaults?.stringArray(forKey: "demoEntryIDs") ?? []).compactMap(UUID.init(uuidString:)))
        #endif
    }

    /// 既定は Gemini（キーと同意があるときだけ使い、無ければ端末の中で裏返す）。日記に合わせて書き直せるのは Gemini だけなので。
    private static var defaultReplySource: ReplySource { .gemini }

    var needsGeminiConsentOnHome: Bool {
        #if DEBUG
        if DemoLaunch.enabled { return false }
        #endif
        return !offeredGeminiConsent && replySource == .gemini && !geminiConsent
            && (try? apiKey().isEmpty) == false
    }

    /// Gemini に送らないと決めたら、端末の中で裏返す。
    func declineGeminiConsent(in context: ModelContext) {
        replySource = .onDevice
        Task { await becameActive(in: context) }
    }

    func acceptGeminiConsent(in context: ModelContext) {
        geminiConsent = true
        replySource = .gemini
        // 同意の直前に失敗した処理も、新しい設定でやり直す。
        for id in Array(generations.keys) { finishGeneration(for: id, cancel: true) }
        Task { await becameActive(in: context) }
    }

    func apiKey() throws -> String {
        #if DEBUG
        if DemoLaunch.enabled || DemoLaunch.emptyStore { return demoAPIKey }
        #endif
        return try Keychain.load()
    }

    private func storeAPIKey(_ key: String) throws {
        #if DEBUG
        if DemoLaunch.enabled || DemoLaunch.emptyStore {
            demoAPIKey = key
            return
        }
        #endif
        try Keychain.save(key)
    }

    func saveAPIKey(_ input: String) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard try apiKey() != key else { return }
        try storeAPIKey(key)
        invalidateModelList()
    }

    func loadModels() async {
        do {
            _ = try await modelList(refresh: true)
        } catch {
            if !Task.isCancelled, !(error is CancellationError) {
                modelsError = error.localizedDescription
            }
        }
    }

    func saveDraft(entry: Entry?, day: Date, text: String, photos: [Data], in context: ModelContext) throws -> Entry {
        let target = try entryForEditing(entry, day: day, in: context)
        let textChanged = target.text != text
        let photosChanged = target.photos != photos
        guard textChanged || photosChanged else { return target }
        target.editingText = nil
        if photosChanged { try target.setPhotos(photos) }
        target.updatedAt = .now
        guard textChanged else {
            try commit(context)
            return target
        }
        let notificationID = target.notificationID
        if target.sealedAt != nil { target.needsResealConfirmation = true }
        target.text = text
        target.sealedAt = nil
        target.openAt = nil
        target.notificationID = nil
        target.deliveryDismissed = false
        clearReply(for: target, state: .none)
        try commit(context)
        cancelWork(for: target.id, notificationID: notificationID)
        return target
    }

    /// 届けたあとの日記を直している途中の文を、元の日記はそのままで取っておく。nil で捨てる。
    func keepEditing(_ text: String?, for entry: Entry, in context: ModelContext) throws {
        guard entry.editingText != text else { return }
        entry.editingText = text
        try commit(context)
    }

    func seal(entry existing: Entry?, day: Date, text: String, photos: [Data], in context: ModelContext) throws {
        try requireText(text)
        let now = Date()
        let entry = try entryForEditing(existing, day: day, in: context)
        try entry.setPhotos(photos)
        let priorNotificationID = entry.notificationID
        let calendar = Calendar.current
        let earliest = calendar.date(byAdding: .day, value: 1, to: entry.day) ?? now
        entry.text = text
        entry.level = level
        entry.sealedAt = now
        entry.openAt = DiaryLogic.nextOpeningTime(
            savedAt: max(now, earliest.addingTimeInterval(-1)),
            hour: openingHour, minute: openingMinute, calendar: calendar
        )
        entry.updatedAt = now
        entry.notificationID = nil
        entry.deliveryDismissed = false
        entry.needsResealConfirmation = nil
        entry.editingText = nil
        clearReply(for: entry, state: .generating)
        try commit(context)
        cancelWork(for: entry.id, notificationID: priorNotificationID)
        launchGeneration(for: entry, in: context, requestNotificationPermission: true)
        routeToSupportIfNeeded(entry)
        Task { await scheduleNudges(in: context) }
    }

    /// 裏返さずにしまう。返事は作らず、翌日に何も届かない（しんどい夜に、明るく言い換えられたくないとき）。
    func keep(entry existing: Entry?, day: Date, text: String, photos: [Data], in context: ModelContext) throws {
        try requireText(text)
        let now = Date()
        let entry = try entryForEditing(existing, day: day, in: context)
        try entry.setPhotos(photos)
        let priorNotificationID = entry.notificationID
        entry.text = text
        entry.sealedAt = now
        entry.openAt = nil
        entry.openedAt = nil
        entry.updatedAt = now
        entry.notificationID = nil
        entry.deliveryDismissed = true
        entry.needsResealConfirmation = nil
        entry.editingText = nil
        clearReply(for: entry, state: .kept)
        try commit(context)
        cancelWork(for: entry.id, notificationID: priorNotificationID)
        routeToSupportIfNeeded(entry)
        Task { await scheduleNudges(in: context) }
    }

    private func routeToSupportIfNeeded(_ entry: Entry) {
        if DiarySafety.check(DiaryMarkup.plainText(entry.text)) == .crisis {
            router.route = .init(entryID: entry.id, opensReply: false)
        }
    }

    func retry(_ entry: Entry, in context: ModelContext) throws {
        guard entry.sealedAt != nil, entry.replyState != .kept, entry.replyState != .skipped,
              generations[entry.id] == nil else { return }
        try requireText(entry.text)
        entry.deliveryDismissed = false
        clearReply(for: entry, state: .generating)
        try commit(context)
        launchGeneration(for: entry, in: context, checkPendingDelivery: true)
    }

    func becameActive(in context: ModelContext) async {
        do {
            if notificationsDenied, try await notifications.canSend(requestWhenNeeded: false) {
                notificationsDenied = false
            }
            let entries = try context.fetch(FetchDescriptor<Entry>())
            try migrateEveningDelivery(entries, in: context)
            updateTodayWidget(in: context, reload: true)
            for entry in entries where entry.replyState == .skipped {
                try finishSkipped(entry, in: context)
            }
            _ = try restartPendingGenerations(in: context)
            let unreservedIDs = entries.filter { unreservedDate(for: $0) != nil }.map(\.id)
            for id in unreservedIDs { await scheduleDelivery(for: id, in: context) }
            await scheduleNudges(in: context)
        } catch {
            notificationError = error.localizedDescription
        }
    }

    private func restartPendingGenerations(in context: ModelContext) throws -> [Task<Void, Never>] {
        try pendingGenerations(in: context).map { entry in
            if let generation = generations[entry.id] { return generation.task }
            if entry.replyState != .generating || entry.replyError != nil {
                entry.replyState = .generating
                entry.replyError = nil
                try commit(context)
            }
            return launchGeneration(for: entry, in: context)
        }
    }

    private func pendingGenerations(in context: ModelContext) throws -> [Entry] {
        try context.fetch(FetchDescriptor<Entry>()).filter {
            $0.sealedAt != nil && ($0.replyState == .generating || $0.replyState == .failed)
        }
    }

    func scheduleRefresh(in context: ModelContext) {
        guard let entries = try? pendingGenerations(in: context), !entries.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func refresh(in context: ModelContext) async {
        do {
            let tasks = try restartPendingGenerations(in: context)
            // 期限切れで中断しても、次の実行機会を確保する。
            scheduleRefresh(in: context)
            await withTaskCancellationHandler {
                for task in tasks { await task.value }
            } onCancel: {
                for task in tasks { task.cancel() }
            }
            if try pendingGenerations(in: context).isEmpty {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            }
        } catch {
            notificationError = error.localizedDescription
        }
    }

    private func migrateEveningDelivery(_ entries: [Entry], in context: ModelContext) throws {
        guard let defaults, !defaults.bool(forKey: Setting.migratedEveningDelivery) else { return }
        let now = Date.now
        let calendar = Calendar.current
        var replacedNotices: [UUID] = []
        for entry in entries {
            guard entry.sealedAt != nil, entry.replyState != .skipped, entry.openedAt == nil, !entry.deliveryDismissed,
                  let date = entry.openAt, date > now else { continue }
            if usesLegacyMorningTime, let evening = calendar.date(
                bySettingHour: Self.defaultOpeningHour, minute: 0, second: 0, of: date
            ) {
                entry.openAt = evening
            }
            // 同じ配達時刻を使う場合も、予約済みの通知は新しい文面で入れ直す。
            if let notice = entry.notificationID {
                replacedNotices.append(notice)
                entry.notificationID = nil
            }
        }
        if context.hasChanges { try commit(context) }
        for notice in replacedNotices { notifications.cancel(notice) }
        if usesLegacyMorningTime { defaults.set(openingHour, forKey: Setting.hour) }
        defaults.set(true, forKey: Setting.migratedEveningDelivery)
    }

    #if DEBUG
    func isDemoDiary(_ entry: Entry) -> Bool {
        demoEntryIDs.contains(entry.id)
    }

    func insertDemoDiaries(in context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<Entry>())
        let occupiedDays = Set(existing.map(\.day))
        let entries = try DemoDiaries.entries(excluding: occupiedDays, now: .now)
        guard !entries.isEmpty else { return }

        let previousIDs = demoEntryIDs
        demoEntryIDs = previousIDs.intersection(existing.map(\.id)).union(entries.map(\.id))
        for entry in entries { context.insert(entry) }
        do {
            try commit(context)
        } catch {
            demoEntryIDs = previousIDs
            throw error
        }
    }

    func deleteDemoDiaries(in context: ModelContext) throws {
        let entries = try context.fetch(FetchDescriptor<Entry>()).filter { isDemoDiary($0) }
        for entry in entries { try delete(entry, in: context) }
        demoEntryIDs = []
    }

    func reopenNow(_ entry: Entry, in context: ModelContext) throws {
        guard entry.isSealed(at: .now) else { return }
        let notice = entry.notificationID
        entry.openAt = .now
        entry.notificationID = nil
        entry.deliveryDismissed = true
        try commit(context)
        if let notice { notifications.cancel(notice) }
        deliveries[entry.id] = nil
        router.route = .init(entryID: entry.id, opensReply: false)
    }

    func testNotification(_ entry: Entry, in context: ModelContext) async throws {
        let entryID = entry.id
        guard try await notifications.canSend(requestWhenNeeded: true) else {
            notificationsDenied = true
            throw DiaryError.notificationsDenied
        }
        notificationsDenied = false
        guard let current = try lookup(entryID, in: context) else { return }
        let diary = current.reply?.diary ?? ""
        if let prior = demos[entryID] ?? current.demoNotificationID { notifications.cancel(prior, kind: .demo) }
        let demoID = UUID()
        current.demoNotificationID = demoID
        try commit(context)
        demos[entryID] = demoID
        do {
            try await notifications.schedule(
                id: demoID, entryID: entryID, date: Date().addingTimeInterval(5), diary: diary, kind: .demo
            )
        } catch {
            if demos[entryID] == demoID { demos[entryID] = nil }
            throw error
        }
        if demos[entryID] != demoID { notifications.cancel(demoID, kind: .demo) }
    }
    #endif

    func delete(_ entry: Entry, in context: ModelContext) throws {
        let id = entry.id
        let notificationID = entry.notificationID
        #if DEBUG
        let demoNotificationID = entry.demoNotificationID
        #endif
        context.delete(entry)
        try commit(context)
        cancelWork(for: id, notificationID: notificationID)
        #if DEBUG
        if let demoNotificationID { notifications.cancel(demoNotificationID, kind: .demo) }
        #endif
        if router.route?.entryID == id { router.route = nil }
    }

    func deleteAll(in context: ModelContext) throws {
        let previousKey = try apiKey()
        let entries = try context.fetch(FetchDescriptor<Entry>())
        try storeAPIKey("")
        for entry in entries { context.delete(entry) }
        do {
            try commit(context)
        } catch {
            try storeAPIKey(previousKey)
            throw error
        }
        for id in Array(generations.keys) { finishGeneration(for: id, cancel: true) }
        deliveries.removeAll()
        nudgeTask?.cancel()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
        #if DEBUG
        demos.removeAll()
        demoEntryIDs = []
        #endif
        notifications.cancelAll()
        notificationError = nil
        router.route = nil
        invalidateModelList()
        level = .firm
        openingHour = Self.defaultOpeningHour
        openingMinute = 0
        modelName = ""
        geminiConsent = false
        defaults?.removeObject(forKey: "hasCompletedOnboarding")
    }

    func markOpened(_ entry: Entry, in context: ModelContext) throws {
        guard entry.openedAt == nil, !entry.isSealed(at: .now), entry.reply != nil else { return }
        let notice = entry.notificationID
        entry.openedAt = .now
        try commit(context)
        if let notice { notifications.cancel(notice) }
    }

    func choose(_ choice: TruthChoice, for entry: Entry, in context: ModelContext) throws {
        guard !entry.isSealed(at: .now), entry.reply?.skipped == false else { return }
        entry.truth = choice
        try commit(context)
    }

    private func modelList(refresh: Bool) async throws -> [GeminiModel] {
        let key = try apiKey()
        guard !key.isEmpty else { throw GeminiError.missingAPIKey }
        #if DEBUG
        if DemoLaunch.mockGemini {
            let model = GeminiModel(name: "gemini-demo", displayName: "Gemini デモ")
            models = [model]
            modelName = model.name
            return models
        }
        #endif
        if let modelTask, modelKey == key { return try await modelTask.value }
        if !refresh, modelKey == key, !models.isEmpty { return models }

        invalidateModelList()
        modelKey = key
        modelsLoading = true
        let requestID = UUID()
        modelRequestID = requestID
        let client = gemini
        let request = Task { try await client.loadModels(apiKey: key) }
        modelTask = request
        defer {
            if modelRequestID == requestID {
                modelTask = nil
                modelRequestID = nil
                modelsLoading = false
            }
        }
        let result = try await request.value
        guard modelRequestID == requestID else { throw CancellationError() }
        models = result
        modelName = GeminiClient.preferredModel(in: result, saved: modelName)?.name ?? ""
        return result
    }

    private func invalidateModelList() {
        modelTask?.cancel()
        modelTask = nil
        modelRequestID = nil
        modelKey = nil
        models = []
        modelsLoading = false
        modelsError = nil
    }

    @discardableResult
    private func launchGeneration(
        for entry: Entry, in context: ModelContext, requestNotificationPermission: Bool = false,
        checkPendingDelivery: Bool = false
    ) -> Task<Void, Never> {
        let entryID = entry.id
        let id = UUID()
        let text = DiaryMarkup.plainText(entry.text)
        let level = entry.level
        let task = Task {
            guard generations[entryID]?.id == id else { return }
            defer { finishGeneration(for: entryID, matching: id) }
            // 通知の許可と予約は生成を待たずに進める。
            let delivery = Task { @MainActor in
                await scheduleDelivery(
                    for: entryID, in: context, requestPermission: requestNotificationPermission,
                    checkPending: checkPendingDelivery
                )
            }
            await withTaskCancellationHandler {
                await generate(text: text, level: level, entryID: entryID, id: id, in: context)
                await delivery.value
            } onCancel: {
                delivery.cancel()
            }
        }
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: Self.refreshIdentifier) { [weak self] in
            MainActor.assumeIsolated { self?.finishGeneration(for: entryID, matching: id, cancel: true) }
        }
        generations[entryID] = Generation(id: id, task: task, backgroundTask: backgroundTask)
        return task
    }

    private func finishGeneration(for entryID: UUID, matching id: UUID? = nil, cancel: Bool = false) {
        guard let generation = generations[entryID], id == nil || generation.id == id else { return }
        generations[entryID] = nil
        if cancel { generation.task.cancel() }
        if generation.backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(generation.backgroundTask) }
    }

    private func generate(text: String, level: Level, entryID: UUID, id: UUID, in context: ModelContext) async {
        do {
            try Task.checkCancellation()
            let recent = try recentLines(excluding: entryID, in: context)
            let reply = try await requestReply(text: text, level: level, recent: recent)
            try Task.checkCancellation()
            guard generations[entryID]?.id == id, let entry = try lookup(entryID, in: context) else { return }
            entry.replyData = try JSONEncoder().encode(reply)
            entry.replyState = reply.skipped ? .skipped : .ready
            if reply.skipped {
                try finishSkipped(entry, in: context)
                await scheduleNudges(in: context)
            } else {
                try commit(context)
            }
        } catch {
            guard !Task.isCancelled, generations[entryID]?.id == id,
                  let entry = try? lookup(entryID, in: context) else { return }
            entry.replyState = .failed
            entry.replyError = Self.displayedReplyError(error.localizedDescription)
            if (try? commit(context)) == nil {
                notificationError = "裏返しの状態を保存できませんでした。"
            }
        }
    }

    /// 最近の日記に書き足した言葉。新しい順。同じ言葉が続かないように使う。
    /// Gemini は日記全体を書き直すので、一言（items）だけでなく、日記に足された部分も渡す。
    private func recentLines(excluding entryID: UUID, in context: ModelContext) throws -> [String] {
        var latest = FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        latest.fetchLimit = 30
        let entries = try context.fetch(latest).filter { $0.id != entryID }
        return entries.enumerated().flatMap { index, entry -> [String] in
            guard let reply = entry.reply, !reply.skipped else { return [] }
            var lines = reply.items.map(\.reply)
            // 差分は文字数の積だけ計算がかかるので、直近の短い日記だけ。
            let original = DiaryMarkup.plainText(entry.text)
            if index < 5, !reply.diary.isEmpty, original.count + reply.diary.count < 2000 {
                lines += DiaryDiff.segments(original: original, reversed: reply.diary).compactMap {
                    if case .added(let text) = $0, text.count >= 8 { text } else { nil }
                }
            }
            return lines
        }
    }

    private func finishSkipped(_ entry: Entry, in context: ModelContext) throws {
        guard entry.openAt != nil || entry.openedAt == nil || !entry.deliveryDismissed || entry.notificationID != nil
        else { return }
        let notice = entry.notificationID
        entry.openAt = nil
        entry.openedAt = entry.openedAt ?? .now
        entry.deliveryDismissed = true
        entry.notificationID = nil
        try commit(context)
        deliveries[entry.id] = nil
        if let notice { notifications.cancel(notice) }
    }

    static func displayedReplyError(_ error: String) -> String {
        // 端末内モデルと保存済みのエラーを、画面と同じ言葉で表示する。
        error.replacingOccurrences(of: "返事を作れませんでした", with: "裏返せませんでした")
            .replacingOccurrences(of: "返事をうまく作れませんでした", with: "うまく裏返せませんでした")
            .replacingOccurrences(of: "返事を作り直してください", with: "裏返し直してください")
    }

    private func requestReply(text: String, level: Level, recent: [String]) async throws -> ReplyPayload {
        if DiarySafety.check(text) != .none {
            return ReplyPayload(skipped: true, note: "今日は、思ったことをそのまま残しておくだけでいいよ。", items: [], diary: "")
        }
        #if DEBUG
        if DemoLaunch.mockGemini { return DemoLaunch.mockReply }
        #endif
        if replySource == .onDevice {
            return try await OnDeviceReply.generate(original: text, level: level, recent: recent)
        }
        // 同意やキーが無いうちは送らずに、端末の中で裏返す。「失敗」のまま21時を迎えないように。
        guard geminiConsent else {
            geminiFallbackReason = "Gemini に日記を送ることに、まだ同意していません。"
            return try await OnDeviceReply.generate(original: text, level: level, recent: recent)
        }
        guard let key = try? apiKey(), !key.isEmpty else {
            geminiFallbackReason = "APIキーが入っていません。"
            return try await OnDeviceReply.generate(original: text, level: level, recent: recent)
        }
        // 毎晩同じ言い回しにならないよう、最近の言葉の書き出しだけを渡す。過去の日記の中身は送らない。
        let hints = recent.map { String($0.filter { !$0.isNumber }.prefix(14)) }
        do {
            let available = try await modelList(refresh: false)
            try Task.checkCancellation()
            guard replySource == .gemini, geminiConsent else { throw DiaryError.geminiConsentRequired }
            guard try apiKey() == key else { throw DiaryError.keyChanged }
            guard let model = GeminiClient.preferredModel(in: available, saved: modelName) else {
                throw GeminiError.noModels
            }
            let reply = try await gemini.generateWithFallback(
                original: text, level: level, primary: model.name, models: available, apiKey: key, recent: hints
            )
            geminiFallbackReason = nil
            return reply
        } catch let error as DiaryError {
            throw error
        } catch {
            try Task.checkCancellation()
            // 寝る前に封をしてすぐ閉じると、失敗したままやり直す機会がなく、21時に中身のない通知が届いていた。
            // Gemini に届かないときは端末の中で裏返し、約束の時刻には必ず届ける。理由は設定に出す。
            geminiFallbackReason = error.localizedDescription
            return try await OnDeviceReply.generate(original: text, level: level, recent: recent)
        }
    }

    /// 同意やキーが無くても、Gemini に届かなくても、端末の中で裏返して届けられる。
    private var canReverse: Bool { true }

    func latestDeliveredDiary(in entries: [Entry], at date: Date) -> Entry? {
        entries.first { entry in
            guard !entry.deliveryDismissed, let delivery = entry.openAt, delivery <= date else { return false }
            return entry.status(at: date) == .delivered && entry.reply?.skipped == false
        }
    }

    private func updateTodayWidget(in context: ModelContext, reload: Bool = false) {
        guard defaults != nil, let shared = TodayWidgetState.sharedDefaults else { return }
        let candidates = FetchDescriptor<Entry>(
            predicate: #Predicate { $0.sealedAt != nil && $0.openedAt == nil && $0.openAt != nil && !$0.deliveryDismissed },
            sortBy: [SortDescriptor(\.day, order: .reverse)]
        )
        guard let entries = try? context.fetch(candidates) else { return }
        let now = Date.now
        var state = TodayWidgetState.talk
        if let delivered = latestDeliveredDiary(in: entries, at: now), let delivery = delivered.openAt {
            state = .delivered(delivery: delivery, diaryID: delivered.id)
        } else {
            for entry in entries {
                guard let delivery = entry.openAt else { continue }
                let replyReady = entry.replyState == .ready && entry.reply?.skipped == false
                let generating = entry.replyState == .generating || entry.replyState == .failed
                guard replyReady || (generating && canReverse) else { continue }
                state = .waiting(delivery: delivery, diaryID: entry.id, replyReady: replyReady)
                break
            }
        }
        let previous = shared.data(forKey: TodayWidgetState.defaultsKey).flatMap {
            try? JSONDecoder().decode(TodayWidgetState.self, from: $0)
        }
        if previous != state, let data = try? JSONEncoder().encode(state) {
            shared.set(data, forKey: TodayWidgetState.defaultsKey)
        } else if !reload {
            return
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func deliveryDate(for entry: Entry) -> Date? {
        guard entry.sealedAt != nil, entry.openedAt == nil, !entry.deliveryDismissed,
              let date = entry.openAt, date > .now else { return nil }
        switch entry.replyState {
        case .ready: return date
        // 届けられる見込みがあるときだけ、できる前から予約する。
        case .generating, .failed: return canReverse ? date : nil
        case .none, .skipped, .kept: return nil
        }
    }

    private func unreservedDate(for entry: Entry) -> Date? {
        entry.notificationID == nil ? deliveryDate(for: entry) : nil
    }

    private func scheduleDelivery(
        for entryID: UUID, in context: ModelContext, requestPermission: Bool = false, checkPending: Bool = false
    ) async {
        #if DEBUG
        guard !DemoLaunch.mockGemini else { return }
        #endif
        guard !Task.isCancelled, deliveries[entryID] == nil else { return }
        let id = UUID()
        deliveries[entryID] = id
        defer { if deliveries[entryID] == id { deliveries[entryID] = nil } }
        do {
            guard let entry = try lookup(entryID, in: context), deliveryDate(for: entry) != nil else { return }
            let allowed = try await notifications.canSend(requestWhenNeeded: requestPermission)
            guard !Task.isCancelled, deliveries[entryID] == id else { return }
            if requestPermission { notificationsDenied = !allowed }
            guard allowed else { return }
            if checkPending, let previous = entry.notificationID, !(await notifications.isPending(previous)) {
                guard !Task.isCancelled, deliveries[entryID] == id, entry.notificationID == previous,
                      deliveryDate(for: entry) != nil else { return }
                entry.notificationID = nil
                try commit(context)
            }
            guard let date = unreservedDate(for: entry) else { return }
            try await notifications.schedule(id: id, entryID: entryID, date: date)
            guard deliveries[entryID] == id, let current = try lookup(entryID, in: context),
                  unreservedDate(for: current) == date else {
                notifications.cancel(id)
                return
            }
            current.notificationID = id
            try commit(context)
            notificationError = nil
        } catch {
            notifications.cancel(id)
            if !Task.isCancelled { notificationError = "通知を予約できませんでした。" }
        }
    }

    /// 届くものがない夜の21時に「今日は書いてみて」を送る。最後に書いた日のあとの、届くものがない夜の2回だけ
    /// （ふつうは翌々日と4日後。裏返さずにしまった日なら、翌日と3日後）。
    /// 毎晩送ると、空いた日数を毎晩突きつけることになり、戻りにくくなる（ペルソナ体験シミュレーション）。
    func scheduleNudges(in context: ModelContext) async {
        #if DEBUG
        guard !DemoLaunch.mockGemini else { return }
        #endif
        let previous = nudgeTask
        previous?.cancel()
        let task = Task {
            // 古い予約の処理が終わってから、最新の日記で予約し直す。
            await previous?.value
            guard !Task.isCancelled else { return }
            await updateNudges(in: context)
        }
        nudgeTask = task
        await task.value
    }

    private func updateNudges(in context: ModelContext) async {
        notifications.cancelNudges()
        guard (try? await notifications.canSend(requestWhenNeeded: false)) == true,
              let entries = try? context.fetch(FetchDescriptor<Entry>()) else { return }
        let calendar = Calendar.current
        let now = Date.now
        let today = DiaryLogic.diaryDay(for: now, calendar: calendar)
        let last = entries.filter { $0.sealedAt != nil }.max { $0.day < $1.day }
        // つらい日のあとは、書くように誘わない。
        if let last, last.replyState == .skipped || DiarySafety.check(DiaryMarkup.plainText(last.text)) != .none { return }
        guard !Task.isCancelled else { return }
        let lastDay = last?.day ?? today
        // 封をした日の翌日は裏返った日記が届くので、送らない。しまった日の翌日は何も届かないので送る。
        let first = last?.replyState == .kept ? 1 : 2
        for (number, offset) in [first, first + 2].enumerated() {
            guard let day = calendar.date(byAdding: .day, value: offset, to: lastDay),
                  let date = calendar.date(bySettingHour: openingHour, minute: openingMinute, second: 0, of: day),
                  date > now else { continue }
            guard !Task.isCancelled else { return }
            try? await notifications.scheduleNudge(at: date, number: number)
            if Task.isCancelled { notifications.cancelNudges() }
        }
    }

    private func cancelWork(for id: UUID, notificationID: UUID?) {
        finishGeneration(for: id, cancel: true)
        deliveries[id] = nil
        if let notificationID { notifications.cancel(notificationID) }
        #if DEBUG
        if let demo = demos.removeValue(forKey: id) { notifications.cancel(demo, kind: .demo) }
        #endif
    }

    private func lookup(_ id: UUID, in context: ModelContext) throws -> Entry? {
        var request = FetchDescriptor<Entry>(predicate: #Predicate<Entry> { $0.id == id })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func clearReply(for entry: Entry, state: ReplyState) {
        entry.replyData = nil
        entry.replyError = nil
        entry.openedAt = nil
        entry.truth = nil
        entry.replyState = state
    }

    /// day は書き始めた日。書いている間に午前4時をまたいでも、その日の日記にする。
    private func entryForEditing(_ entry: Entry?, day: Date, in context: ModelContext) throws -> Entry {
        if let saved = try entry ?? context.fetch(
            FetchDescriptor<Entry>(predicate: #Predicate<Entry> { $0.day == day })
        ).first {
            return saved
        }
        let draft = Entry(day: day)
        context.insert(draft)
        return draft
    }

    private func requireText(_ text: String) throws {
        guard !DiaryMarkup.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DiaryError.empty
        }
    }

    private func commit(_ context: ModelContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw DiaryError.storage
        }
        updateTodayWidget(in: context)
    }

    private enum DiaryError: LocalizedError {
        case empty, notificationsDenied, keyChanged, storage, geminiConsentRequired

        var errorDescription: String? {
            switch self {
            case .empty: "日記の本文を書いてください。"
            case .notificationsDenied: "設定で通知を許可してください。"
            case .keyChanged: "APIキーを変更しました。裏返し直してください。"
            case .storage: "日記を保存できませんでした。"
            case .geminiConsentRequired: "日記を Google の Gemini に送ってよいか、設定で選んでください。"
            }
        }
    }
}
