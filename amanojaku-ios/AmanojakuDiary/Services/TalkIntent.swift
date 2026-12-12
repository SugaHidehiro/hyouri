import AppIntents

struct TalkAboutTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "今日のことを話す"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !HYOURI_WIDGET_EXTENSION
        AppRouter.shared.talkRequested = true
        #endif
        return .result()
    }
}

#if !HYOURI_WIDGET_EXTENSION
struct DiaryShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkAboutTodayIntent(),
            phrases: [
                "\(.applicationName) で今日のことを話す",
                "\(.applicationName) に話す",
            ],
            shortTitle: "今日のことを話す",
            systemImageName: "mic.fill"
        )
    }
}
#endif
