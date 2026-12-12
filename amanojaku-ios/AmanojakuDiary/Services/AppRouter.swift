import Foundation
import Observation

@MainActor @Observable
final class AppRouter {
    struct Route: Equatable {
        let entryID: UUID
        let opensReply: Bool
    }

    static let shared = AppRouter()
    var route: Route?
    var talkRequested = false
    var showingDetailSheet = false
}
