import Foundation

public enum TodayWidgetState: Codable, Equatable, Sendable {
    case talk
    case waiting(delivery: Date, diaryID: UUID, replyReady: Bool)
    case delivered(delivery: Date, diaryID: UUID)

    public static let defaultsKey = "todayWidgetState"

    public static var sharedDefaults: UserDefaults? {
        // App Groups に対応する署名でのみ、両ターゲットの Info に group.local.p2hacks.amanojaku を設定する。
        guard let groupID = Bundle.main.object(forInfoDictionaryKey: "TodayWidgetAppGroup") as? String,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil else {
            return nil
        }
        return UserDefaults(suiteName: groupID)
    }
}
