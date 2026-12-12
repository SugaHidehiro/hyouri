@main
struct CoreChecks {
    static func main() async throws {
        let diary = DiaryLogicChecks()
        try diary.promptKeepsWebExamplesAndDirection()
        try diary.parsesFencedJSONWithSurroundingTextAndQuotedBraces()
        try diary.parsesSkippedShape()
        try diary.preservesNeutralOnlyDiary()
        try diary.decodesSavedReplyWithoutDiary()
        for text in DiaryLogicChecks.invalidResponses { try diary.rejectsInvalidResponses(text) }
        try diary.determinesFourOverallMoods()
        try diary.openingTimeHonorsCutoffAndMonthBoundary()
        print("プロンプト、応答パース、全体の気分、届く時刻を確認しました。")

        let markup = DiaryMarkupChecks()
        try markup.parsesLinesAndBoldSpans()
        try markup.stripsSupportedMarkupAndPreservesOtherText()
        try markup.comparisonKeepsSourceFormatting()
        print("日記の書式の解析と平文化を確認しました。")

        let gemini = GeminiChecks()
        try await gemini.modelFilteringPaginationDeduplicationAndPreference()
        try await gemini.retries503AndSkipsMissingFallback()
        for status in [429, 500, 504] { try await gemini.retriesOtherTransientStatuses(status) }
        print("モデルの絞り込みと既定選択、再試行、404 の切り替え先の除外を確認しました。")
    }
}
