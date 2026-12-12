import AmanojakuCore
import Foundation
import SwiftData

enum ReplyState: String {
    /// kept：本人が「裏返さずに保存」を選んだ。返事は作らず、何も届かない。
    case none, generating, ready, failed, skipped, kept
}

enum EntryStatus {
    case draft, sealed, generating, failed, delivered, read

    var label: String {
        switch self {
        case .draft: "下書き"
        case .sealed: "届くのを待っています"
        case .generating: "裏返しています"
        case .failed: "裏返せませんでした"
        case .delivered: "未読"
        case .read: ""
        }
    }

    var icon: String {
        switch self {
        case .draft: "square.and.pencil"
        case .sealed: "envelope"
        case .generating: "hourglass"
        case .failed: "exclamationmark.circle"
        case .delivered: "envelope.badge"
        case .read: "envelope.open"
        }
    }
}

enum TruthChoice: String, CaseIterable, Identifiable {
    case original, amanojaku, both

    var id: Self { self }

    var label: String {
        switch self {
        case .original: "自分の見方"
        case .amanojaku: "裏の見方"
        case .both: "どっちも"
        }
    }
}

@Model
final class Entry {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var day: Date
    var text: String
    @Attribute(.externalStorage) private var photoData: Data? = nil
    var createdAt: Date
    var updatedAt: Date
    var sealedAt: Date?
    var openAt: Date?
    var openedAt: Date?
    var notificationID: UUID?
    // 既存の SwiftData ストアと同じスキーマを保つ。
    var demoNotificationID: UUID?
    var deliveryDismissed = false
    var replyData: Data?
    var replyError: String?
    var needsResealConfirmation: Bool?
    /// 届けたあとの日記を直している途中の文。保存するか、やめるまで残す。
    var editingText: String?

    private var levelRaw: String
    private var replyStateRaw: String
    private var truthRaw: String?

    init(day: Date, text: String = "") {
        let now = Date()
        id = UUID()
        self.day = Calendar.current.startOfDay(for: day)
        self.text = text
        createdAt = now
        updatedAt = now
        levelRaw = Level.firm.rawValue
        replyStateRaw = ReplyState.none.rawValue
    }

    var photos: [Data] {
        guard let photoData else { return [] }
        return (try? PropertyListDecoder().decode([Data].self, from: photoData)) ?? []
    }

    func setPhotos(_ photos: [Data]) throws {
        photoData = photos.isEmpty ? nil : try PropertyListEncoder().encode(photos)
    }

    var level: Level {
        get { Level(rawValue: levelRaw) ?? .firm }
        set { levelRaw = newValue.rawValue }
    }

    var replyState: ReplyState {
        get { ReplyState(rawValue: replyStateRaw) ?? .none }
        set { replyStateRaw = newValue.rawValue }
    }

    var reply: ReplyPayload? {
        guard let replyData else { return nil }
        return try? JSONDecoder().decode(ReplyPayload.self, from: replyData)
    }

    var truth: TruthChoice? {
        get { truthRaw.flatMap(TruthChoice.init(rawValue:)) }
        set { truthRaw = newValue?.rawValue }
    }

    func isSealed(at date: Date) -> Bool {
        openAt.map { date < $0 } ?? false
    }

    func status(at date: Date) -> EntryStatus {
        if replyState == .skipped { return .read }
        guard sealedAt != nil else { return .draft }
        if replyState == .kept { return .read }
        if isSealed(at: date) { return .sealed }
        switch replyState {
        case .none, .generating: return .generating
        case .failed: return .failed
        case .ready: return openedAt == nil ? .delivered : .read
        case .kept, .skipped: return .read
        }
    }
}
