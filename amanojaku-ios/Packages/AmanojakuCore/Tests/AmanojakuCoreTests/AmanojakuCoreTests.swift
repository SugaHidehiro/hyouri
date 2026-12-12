import AmanojakuCore
import Foundation
@testable import CoreChecks
import Testing

struct AmanojakuCoreTests {
    let diary = DiaryLogicChecks()
    let gemini = GeminiChecks()

    @Test func prompt() throws { try diary.promptKeepsWebExamplesAndDirection() }
    @Test func fencedJSON() throws { try diary.parsesFencedJSONWithSurroundingTextAndQuotedBraces() }
    @Test func skippedJSON() throws { try diary.parsesSkippedShape() }
    @Test func neutralOnlyDiary() throws { try diary.preservesNeutralOnlyDiary() }
    @Test func savedReplyWithoutDiary() throws { try diary.decodesSavedReplyWithoutDiary() }
    @Test func overallMood() throws { try diary.determinesFourOverallMoods() }
    @Test func openingTime() throws { try diary.openingTimeHonorsCutoffAndMonthBoundary() }

    @Test(arguments: [DateComponents(day: 1, hour: 23), DateComponents(day: 2, hour: 3)])
    func eveningOpeningTime(_ saved: DateComponents) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var savedDate = saved
        savedDate.year = 2026
        savedDate.month = 1
        let savedAt = try #require(calendar.date(from: savedDate))
        let diaryDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let opening = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 21)))

        #expect(DiaryLogic.diaryDay(for: savedAt, calendar: calendar) == diaryDay)
        #expect(DiaryLogic.nextOpeningTime(savedAt: savedAt, hour: 21, minute: 0, calendar: calendar) == opening)
    }

    @Test func models() async throws { try await gemini.modelFilteringPaginationDeduplicationAndPreference() }
    @Test func fallback() async throws { try await gemini.retries503AndSkipsMissingFallback() }

    @Test(arguments: DiaryLogicChecks.invalidResponses)
    func invalidJSON(_ text: String) throws { try diary.rejectsInvalidResponses(text) }

    @Test(arguments: [429, 500, 504])
    func otherRetryableStatuses(_ status: Int) async throws { try await gemini.retriesOtherTransientStatuses(status) }
}


@Test func moodBalanceLeansWithTheDay() {
    let up = Remark(quote: "a", mood: .positive, reply: "x")
    let down = Remark(quote: "b", mood: .negative, reply: "y")
    #expect(ReplyPayload(skipped: false, note: "", items: [up, up], diary: "").moodBalance == 1)
    #expect(ReplyPayload(skipped: false, note: "", items: [up, down], diary: "").moodBalance == 0)
    #expect(ReplyPayload(skipped: false, note: "", items: [down, down, up], diary: "").moodBalance! < 0)
    #expect(ReplyPayload(skipped: false, note: "", items: [], diary: "").moodBalance == nil)
    #expect(ReplyPayload(skipped: true, note: "n", items: [up], diary: "").moodBalance == nil)
}
