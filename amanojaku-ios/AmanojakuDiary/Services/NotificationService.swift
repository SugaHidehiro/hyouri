import UIKit
import UserNotifications

@MainActor
struct NotificationService {
    enum Kind: String {
        case reply
        #if DEBUG
        case demo
        #endif

        var title: String {
            switch self {
            case .reply: "昨日の日記が、裏返って届きました！"
            #if DEBUG
            case .demo: "hyouri のテスト通知"
            #endif
            }
        }

        func identifier(for id: UUID) -> String { rawValue + "-" + id.uuidString }
    }

    private let center = UNUserNotificationCenter.current()

    func canSend(requestWhenNeeded: Bool) async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            guard requestWhenNeeded else { return false }
            return try await center.requestAuthorization(options: [.alert, .sound])
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func schedule(
        id: UUID, entryID: UUID, date: Date, diary: String = "", kind: Kind = .reply
    ) async throws {
        let content = UNMutableNotificationContent()
        content.title = kind.title
        switch kind {
        case .reply:
            content.body = "読んだら、今日のことも話しませんか"
        #if DEBUG
        case .demo:
            let excerpt = diary.trimmingCharacters(in: .whitespacesAndNewlines)
            content.body = excerpt.count > 20 ? String(excerpt.prefix(20)) + "…" : excerpt
            if excerpt.isEmpty { content.body = "日記を開く" }
        #endif
        }
        content.sound = .default
        content.userInfo = ["entryID": entryID.uuidString]
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, date.timeIntervalSinceNow), repeats: false
        )
        try await center.add(UNNotificationRequest(
            identifier: kind.identifier(for: id), content: content, trigger: trigger
        ))
    }

    private static let nudgePrefix = "nudge-"

    /// 届くものがない夜に送る、書くきっかけの通知。空いた日数は書かない。
    func scheduleNudge(at date: Date, number: Int) async throws {
        let content = UNMutableNotificationContent()
        content.title = "今夜は届くものがありません"
        content.body = "今日のこと、一言だけ話してみる？明日、裏返して届けます"
        content.sound = .default
        content.userInfo = ["nudge": true]
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        try await center.add(UNNotificationRequest(
            identifier: Self.nudgePrefix + String(number), content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        ))
    }

    func cancelNudges() {
        let identifiers = [0, 1].map { Self.nudgePrefix + String($0) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func isPending(_ id: UUID) async -> Bool {
        let identifier = Kind.reply.identifier(for: id)
        return await center.pendingNotificationRequests().contains { $0.identifier == identifier }
    }

    func cancel(_ id: UUID, kind: Kind = .reply) {
        let identifiers = [kind.identifier(for: id)]
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        DispatchQueue.main.async {
            completionHandler([.banner, .list, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let value = response.notification.request.content.userInfo["entryID"] as? String
        let entryID = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            ? value.flatMap(UUID.init(uuidString:)) : nil
        // UIKit can update its application snapshot when the callback completes.
        DispatchQueue.main.async {
            if let entryID {
                AppRouter.shared.route = .init(entryID: entryID, opensReply: true)
            }
            completionHandler()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    private let notifications = NotificationDelegate()

    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = notifications
        return true
    }
}
