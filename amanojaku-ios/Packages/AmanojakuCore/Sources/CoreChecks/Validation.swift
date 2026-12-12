import AmanojakuCore
import Foundation

struct DiaryMarkupChecks {
    func parsesLinesAndBoldSpans() throws {
        let lines = DiaryMarkup.lines("# 見出し\n- **買い物**と**散歩**\n> 引用\n本文\n")
        try check(lines.map(\.kind) == [.heading, .bullet, .quote, nil, nil])
        try check(lines[1].spans.map(\.text) == ["買い物", "と", "散歩"])
        try check(lines[1].spans.map(\.isBold) == [true, false, true])
        try check(lines[4].spans.isEmpty)
        let multiline = DiaryMarkup.lines("**一行目\n二行目**")
        try check(multiline.map { $0.spans.first?.isBold } == [true, true])
        try check(DiaryMarkup.plainText("**一行目\n二行目**") == "一行目\n二行目")
    }

    func stripsSupportedMarkupAndPreservesOtherText() throws {
        let markup = "# 出来事\r\n- **散歩**\n> 楽しい\n\n普通の # 記号と**片側\n"
        try check(DiaryMarkup.plainText(markup) == "出来事\r\n散歩\n楽しい\n\n普通の # 記号と**片側\n")
        try check(DiaryMarkup.plainText("## 見出し\n  - 字下げ\n*強調*") == "## 見出し\n  - 字下げ\n*強調*")
        try check(DiaryMarkup.plainText("# ****") == "")
        try check(DiaryMarkup.plainText("") == "")
    }

    func comparisonKeepsSourceFormatting() throws {
        let source = "# 図書館\n本が**やっと**見つかった。\n- 3階の棚\n> 一章は読む"
        let reversed = "図書館\n本がやっと見つかった。満足しないでおく。\n3階の棚\n一章は読む"
        let lines = DiaryMarkup.comparisonLines(source: source, reversed: reversed)
        try check(lines.map(\.kind) == [.heading, nil, .bullet, .quote])
        try check(lines.map(\.text) == ["図書館", "本がやっと見つかった。満足しないでおく。", "3階の棚", "一章は読む"])
        try check(lines[1].runs.contains { $0.text == "やっと" && $0.isBold && $0.change == .same })
        try check(lines[1].runs.contains { $0.text.contains("満足しないでおく") && $0.change == .added && !$0.isBold })
        // 裏返った日記で行が消えたり足されたりしても落ちない。
        let merged = DiaryMarkup.comparisonLines(source: "- 一\n- 二", reversed: "一二\n三")
        try check(merged.first?.kind == .bullet)
        try check(merged.map(\.text).joined(separator: "|").contains("三"))
        try check(DiaryMarkup.styledLines("**太字**").first?.runs.first?.isBold == true)
    }
}

struct DiaryLogicChecks {
    func promptKeepsWebExamplesAndDirection() throws {
        let original = "電車/バス\n\"遅れた\""
        for level in Level.allCases {
            let prompt = DiaryLogic.buildPrompt(original, level: level)
            try check(prompt.contains("今回は\(level.label)で書く。"))
            try check(prompt.contains("向きを逆にしない"))
            try check(prompt.contains("items で決めた向きのまま、日記全体を書き直して diary"))
            try check(prompt.contains("書き手本人の一人称"))
            try check(prompt.contains("neutral の部分は原文のまま残してください"))
            try check(prompt.contains("事実は変えないでください"))
            try check(prompt.contains("あまのじゃくの台詞にはせず"))
            try check(prompt.contains("diary: 書き手本人の一人称で書き直した日記の全文"))
            for label in Level.allCases.map(\.label) {
                try check(prompt.components(separatedBy: "- \(label)：").count == 5)
            }
            try check(prompt.contains("ゼミの発表を先生に褒められた。準備してきた分が届いたと思う。"))
            try check(prompt.contains("決まり文句に頼らず"))
            // 良いことは喜びを否定せず、浮かれた行動にだけブレーキをかける（2026-12-09 案B）。
            try check(prompt.contains("喜びや成果そのものを疑ったり"))
            try check(!prompt.contains("足をすくわれる"))
            try check(prompt.contains("電車を一本逃して、バイトに5分遅れた。焦ったけど、5分で滑り込めたし"))
            try check(prompt.hasSuffix(#""電車/バス\n\"遅れた\"""#))
        }
    }

    func parsesFencedJSONWithSurroundingTextAndQuotedBraces() throws {
        let text = "説明 {例}\n```json\n" + Self.validJSON + "\n```\n以上。"
        let payload = try DiaryLogic.parseResponse(text)
        try check(payload == ReplyPayload(
            skipped: false, note: "",
            items: [Remark(quote: "{発表}", mood: .positive, reply: "浮かれるのは今日だけな")],
            diary: "{発表}を褒められた。浮かれるのは今日だけにしよう。"
        ))
    }

    static let invalidResponses = [
        "壊れた JSON {", #"{"skipped":false,"note":"","items":[]}"#,
        #"{"skipped":false,"note":"","items":[{"quote":"原文","mood":"positive","reply":"返事"}]}"#,
        #"{"skipped":false,"note":"","items":[{"quote":"原文","mood":"positive","reply":"返事"}],"diary":" "}"#,
        #"{"skipped":false,"items":[],"diary":"日記"}"#,
        #"{"skipped":true,"note":" ","items":[],"diary":""}"#,
        #"{"skipped":1,"note":"大変だったね","items":[],"diary":""}"#,
        #"{"skipped":true,"note":"大変だったね","items":[{"quote":"原文","mood":"positive","reply":"返事"}],"diary":""}"#,
        #"{"skipped":false,"note":"","items":[{"quote":"原文","mood":"neutral","reply":"返事"}],"diary":"日記"}"#,
        #"{"skipped":false,"note":"","items":[{"quote":"原文","mood":"negative","reply":" "}],"diary":"日記"}"#,
    ]

    func rejectsInvalidResponses(_ text: String) throws {
        do {
            _ = try DiaryLogic.parseResponse(text)
            throw CheckFailure("不正な応答を受理しました")
        } catch DiaryLogic.ResponseError.invalidResponse {}
    }

    func parsesSkippedShape() throws {
        let payload = try DiaryLogic.parseResponse(#"{"skipped":true,"note":"大変だったね。","items":[],"diary":""}"#)
        try check(payload == ReplyPayload(skipped: true, note: "大変だったね。", items: [], diary: ""))
    }

    func preservesNeutralOnlyDiary() throws {
        let payload = try DiaryLogic.parseResponse(
            #"{"skipped":false,"note":"","items":[],"diary":"午後は図書館で本を読んだ。"}"#
        )
        try check(payload.items.isEmpty)
        try check(payload.diary == "午後は図書館で本を読んだ。")
    }

    func decodesSavedReplyWithoutDiary() throws {
        let old = #"{"skipped":false,"note":"","items":[{"quote":"良いこと","mood":"positive","reply":"浮かれない"},{"quote":"嫌なこと","mood":"negative","reply":"大丈夫"}]}"#
        let payload = try JSONDecoder().decode(ReplyPayload.self, from: Data(old.utf8))
        try check(payload.diary == "浮かれない\n大丈夫")
        let encoded = try JSONEncoder().encode(payload)
        let restored = try JSONDecoder().decode(ReplyPayload.self, from: encoded)
        try check(restored == payload)
    }

    func determinesFourOverallMoods() throws {
        let good = Remark(quote: "発表", mood: .positive, reply: "返事")
        let bad = Remark(quote: "電車", mood: .negative, reply: "返事")
        try check(DiaryLogic.overallMood([]) == .neutral)
        try check(DiaryLogic.overallMood([good]) == .positive)
        try check(DiaryLogic.overallMood([bad]) == .negative)
        try check(DiaryLogic.overallMood([good, bad]) == .mixed)
    }

    func openingTimeHonorsCutoffAndMonthBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try require(TimeZone(identifier: "Asia/Tokyo"))
        func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }

        try check(DiaryLogic.nextOpeningTime(savedAt: date(1, 1, 6, 59), hour: 7, minute: 0, calendar: calendar)
            == date(1, 1, 7, 0))
        try check(DiaryLogic.nextOpeningTime(savedAt: date(1, 1, 7, 0), hour: 7, minute: 0, calendar: calendar)
            == date(1, 2, 7, 0))
        try check(DiaryLogic.nextOpeningTime(savedAt: date(1, 31, 7, 0), hour: 7, minute: 0, calendar: calendar)
            == date(2, 1, 7, 0))
        try check(DiaryLogic.nextOpeningTime(savedAt: date(1, 31, 7, 14), hour: 7, minute: 15, calendar: calendar)
            == date(1, 31, 7, 15))
        // 夜中の3時に書いた日記は前の日の日記で、その朝7時に届く。4時を過ぎたらその日の日記になる。
        try check(DiaryLogic.diaryDay(for: date(1, 2, 3, 0), calendar: calendar) == date(1, 1, 0, 0))
        try check(DiaryLogic.diaryDay(for: date(1, 2, 4, 0), calendar: calendar) == date(1, 2, 0, 0))
        try check(DiaryLogic.diaryDay(for: date(1, 1, 23, 30), calendar: calendar) == date(1, 1, 0, 0))
        let lateDay = DiaryLogic.diaryDay(for: date(1, 2, 3, 0), calendar: calendar)
        let earliest = calendar.date(byAdding: .day, value: 1, to: lateDay)!
        try check(DiaryLogic.nextOpeningTime(
            savedAt: max(date(1, 2, 3, 0), earliest.addingTimeInterval(-1)), hour: 7, minute: 0, calendar: calendar
        ) == date(1, 2, 7, 0))
    }

    static let validJSON = #"{"skipped":false,"note":"","items":[{"quote":"{発表}","mood":"positive","reply":"浮かれるのは今日だけな"}],"diary":"{発表}を褒められた。浮かれるのは今日だけにしよう。"}"#
}

struct GeminiChecks {
    func modelFilteringPaginationDeduplicationAndPreference() async throws {
        let transport = ScriptedTransport([
            response(200, """
            {"models":[
              {"name":"models/pro","displayName":"Pro","supportedGenerationMethods":["generateContent"]},
              {"name":"models/flash","supportedGenerationMethods":["generateContent"]},
              {"name":"models/flash-lite","supportedGenerationMethods":["embedContent"]},
              {"name":"models/invalid/path","supportedGenerationMethods":["generateContent"]},
              {"displayName":"Unknown","supportedGenerationMethods":["generateContent"]}
            ],"nextPageToken":"a+b&c"}
            """),
            response(200, """
            {"models":[
              {"name":"models/pro","displayName":"Gemini Pro","supportedGenerationMethods":["generateContent"]},
              {"name":"models/flash-lite","displayName":"Lite","supportedGenerationMethods":["generateContent"]}
            ]}
            """),
        ])
        let models = try await GeminiClient(transport: transport).loadModels(apiKey: "mock-key")
        try check(models.map(\.name) == ["models/pro", "models/flash", "models/flash-lite"])
        try check(models.map(\.displayName) == ["Gemini Pro", "models/flash", "Lite"])
        try check(GeminiClient.preferredModel(in: models, saved: "models/pro")?.name == "models/pro")
        try check(GeminiClient.preferredModel(in: models, saved: "models/old")?.name == "models/flash-lite")
        try check(GeminiClient.preferredModel(in: Array(models.prefix(2)), saved: nil)?.name == "models/flash")
        try check(GeminiClient.preferredModel(in: Array(models.prefix(1)), saved: nil)?.name == "models/pro")
        let requests = await transport.requests
        try check(requests.map(\.httpMethod) == ["GET", "GET"])
        try check(requests.allSatisfy { $0.value(forHTTPHeaderField: "x-goog-api-key") == "mock-key" })
        try check(requests.last?.url?.absoluteString.hasSuffix("?pageToken=a%2Bb%26c") == true)
    }

    func retries503AndSkipsMissingFallback() async throws {
        let success = try JSONSerialization.data(withJSONObject: [
            "candidates": [["content": ["parts": [
                ["thought": true, "text": #"{"skipped":true,"note":"内部の推論","items":[]}"#],
                ["text": DiaryLogicChecks.validJSON],
            ]]]],
        ])
        let transport = ScriptedTransport([
            response(503), response(503), response(404),
            GeminiHTTPResponse(data: success, statusCode: 200),
        ])
        let delays = Delays()
        let client = GeminiClient(transport: transport, sleep: { await delays.record($0) })
        let models = ["pro", "flash-image", "flash-lite-gone", "FLASH-next", "flash-third"].map {
            GeminiModel(name: "models/\($0)", displayName: $0)
        }

        let payload = try await client.generateWithFallback(
            original: "発表", level: .firm, primary: "models/pro", models: models, apiKey: "mock-key"
        )
        try check(payload.items.first?.quote == "{発表}")
        let requests = await transport.requests
        try check(requests.compactMap { $0.url?.lastPathComponent } == [
            "pro:generateContent", "pro:generateContent", "flash-lite-gone:generateContent", "FLASH-next:generateContent",
        ])
        let appliedDelays = await delays.values
        try check(appliedDelays == [.seconds(1), .milliseconds(2500)])
        try check(requests.allSatisfy {
            $0.httpMethod == "POST" && $0.value(forHTTPHeaderField: "x-goog-api-key") == "mock-key"
        })
        let body = try require(requests.first?.httpBody)
        let json = try require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let contents = try require(json["contents"] as? [[String: [[String: String]]]])
        try check(contents.first?["parts"]?.first?["text"] == DiaryLogic.buildPrompt("発表", level: .firm))
        try check(json["generationConfig"] as? [String: String] == ["responseMimeType": "application/json"])
    }

    func retriesOtherTransientStatuses(_ status: Int) async throws {
        let transport = ScriptedTransport([response(status), response(403)])
        let client = GeminiClient(transport: transport, sleep: { _ in })
        do {
            _ = try await client.generateWithFallback(
                original: "本文", level: .firm, primary: "models/pro", models: [], apiKey: "mock-key"
            )
            throw CheckFailure("403 を返したリクエストが成功しました")
        } catch GeminiError.http(403) {}
        let requestCount = await transport.requests.count
        try check(requestCount == 2)
    }

    private func response(_ status: Int, _ text: String = "{}") -> GeminiHTTPResponse {
        GeminiHTTPResponse(data: Data(text.utf8), statusCode: status)
    }
}

private actor ScriptedTransport: GeminiTransport {
    private var responses: [GeminiHTTPResponse]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [GeminiHTTPResponse]) { self.responses = responses }

    func send(_ request: URLRequest) async throws -> GeminiHTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw UnexpectedRequest() }
        return responses.removeFirst()
    }

    private struct UnexpectedRequest: Error {}
}

private actor Delays {
    private(set) var values: [Duration] = []
    func record(_ duration: Duration) { values.append(duration) }
}


private struct CheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    init(_ message: String, file: String = #fileID, line: Int = #line) {
        self.message = "\(file):\(line) \(message)"
    }
}

private func check(_ success: Bool, file: String = #fileID, line: Int = #line) throws {
    guard success else { throw CheckFailure("値が期待と異なります", file: file, line: line) }
}

private func require<T>(_ value: T?, file: String = #fileID, line: Int = #line) throws -> T {
    guard let value else { throw CheckFailure("値がありません", file: file, line: line) }
    return value
}
