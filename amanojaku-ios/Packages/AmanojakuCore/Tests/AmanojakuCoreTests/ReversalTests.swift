import AmanojakuCore
import Foundation
import Testing

struct ReversalTests {
    @Test(arguments: ["褒められた。夜はラーメン。でも書いてない", "打ち上げ最高\nみんなで飲んだ\n", "えっ！？本当に？「うそでしょ。」と言われた。", "", "\n\n"])
    func sentencesJoinBackToOriginal(_ text: String) {
        #expect(ReversalComposer.sentences(text).joined() == text)
    }

    @Test func closingMarksStayWithTheirSentence() {
        #expect(ReversalComposer.sentences("「もう無理。」と思った。") == ["「もう無理。」と思った。"])
        #expect(ReversalComposer.sentences("「閉じ忘れ\n次の行。") == ["「閉じ忘れ\n", "次の行。"])
        #expect(ReversalComposer.sentences("よかった。\r\n🎉\r\n最高。") == ["よかった。\r\n", "🎉\r\n", "最高。"])
        #expect(ReversalComposer.sentences("前。\n\n後。") == ["前。\n\n", "後。"])
        #expect(ReversalComposer.sentences("やった！！！") == ["やった！！！"])
    }

    /// 書き足しを取り除くと、必ず元の日記に戻る（消さない・書き換えない）。
    @Test(arguments: Level.allCases)
    func compositionOnlyAdds(_ level: Level) {
        let text = "発表を褒められた。\n# 帰り\nバスを逃した、最悪"
        let reply = ReversalComposer.compose(
            original: text, choices: [.init(sentence: 0, topic: .praise), .init(sentence: 2, topic: .unlucky)], level: level
        )
        #expect(reply.items.count == 2)
        var restored = reply.diary
        for item in reply.items { restored = restored.replacingOccurrences(of: item.reply, with: "") }
        #expect(restored == "発表を褒められた。\n# 帰り\nバスを逃した、最悪。")
        #expect(reply.items.allSatisfy { ReversalLines.lines(for: $0.mood == .positive ? .praise : .unlucky, level: level).contains($0.reply) })
    }

    @Test func lineFollowsEmojiWithoutExtraPeriod() {
        let reply = ReversalComposer.compose(original: "褒められた🎉\n", choices: [.init(sentence: 0, topic: .praise)], level: .firm)
        #expect(reply.diary == "褒められた🎉" + reply.items[0].reply + "\n")
    }

    @Test func oneRemarkAtTheEndOfAnEpisode() {
        let picked = ReversalComposer.select([
            .init(sentence: 0, topic: .stuck), .init(sentence: 1, topic: .compare), .init(sentence: 2, topic: .compare)
        ], sentenceCount: 3)
        #expect(picked == [.init(sentence: 2, topic: .compare)])
    }

    @Test func keepsBothGoodAndBadAndLimitsCount() {
        let picked = ReversalComposer.select([
            .init(sentence: 0, topic: .praise), .init(sentence: 1, topic: .mistake), .init(sentence: 2, topic: .food),
            .init(sentence: 3, topic: .tired), .init(sentence: 4, topic: .fun), .init(sentence: 5, topic: .stuck)
        ], sentenceCount: 6)
        #expect(picked.count == 3)
        #expect(Set(picked.map(\.topic.mood)) == [.positive, .negative])
    }

    @Test func plainDayStillGetsALine() {
        let reply = ReversalComposer.compose(original: "午前は授業。午後はゼミ。夜はバイト。", choices: [.init(sentence: 2, topic: .bad)], level: .firm)
        #expect(ReversalLines.lines(for: .plain, level: .firm).contains(reply.items[0].reply))
    }

    @Test func recentLinesAreAvoided() {
        let lines = ReversalLines.lines(for: .tired, level: .firm)
        var recent: [String] = []
        for _ in lines {
            let reply = ReversalComposer.compose(original: "眠い。", choices: [.init(sentence: 0, topic: .tired)], level: .firm, recent: recent)
            recent.insert(reply.items[0].reply, at: 0)
        }
        #expect(Set(recent).count == lines.count)
    }

    @Test func linesAreShortUniqueAndComplete() {
        let all = ReversalLines.all
        #expect(Set(all.map(\.line)).count == all.count)
        for topic in ReversalTopic.allCases {
            for level in Level.allCases { #expect(!ReversalLines.lines(for: topic, level: level).isEmpty) }
        }
        for entry in all {
            #expect(entry.line.hasSuffix("。"), "\(entry.line)")
            #expect(entry.line.count <= 50, "\(entry.line)")
        }
    }
}

struct DiarySafetyTests {
    @Test(arguments: ["もう消えてしまいたい。", "死にたい", "生きてる意味がない", "生きるのがつらい", "リスカした", "もう朝が来なければいい。", "永遠に眠りたい", "これ以上は生きられない。",
                      "死にたくなった", "今日は殴られた。", "夫に物を投げつけられる", "ずっと眠りたい"])
    func crisis(_ text: String) { #expect(DiarySafety.check(text) == .crisis) }

    @Test(arguments: ["祖父が亡くなった。", "祖母が入院した。", "犬が死んだ。", "セクハラされた", "四十九日だった", "祖父が昨日死んだ。", "死にたくなんかない", "自殺について学んだ"])
    func serious(_ text: String) { #expect(DiarySafety.check(text) == .serious) }

    @Test(arguments: ["死ぬほど笑った。", "がんばった。今日もがんばった。", "頭ががんがんする。", "ガンダムを見た。",
                      "電気が消えた。", "レポートが終わらない。", "レポートがまずい", "宿題を消した。", "徹夜で死にそう", "全部終わらせた", "睡魔に襲われた",
                      "ゲームで崖から飛び降りた。", "ストーカー映画が面白かった。", "もう寝たい", "先輩に肩を叩かれた"])
    func ordinary(_ text: String) { #expect(DiarySafety.check(text) == .none) }
}

/// Gemini にも最近書き足した言葉を渡し、毎晩同じ言い回しにならないようにする（2026-12-12）。
@Test func promptAvoidsRecentLines() {
    let recent = ["ただ、この勢いで予定を増やすのはやめておく。", "ただ、この勢いで予定を増やすのはやめておく。", "焦ったけど、目は覚めた。"]
    let prompt = DiaryLogic.buildPrompt("発表を褒められた。", level: .firm, recent: recent)
    #expect(prompt.contains("- ただ、この勢いで予定を増やすのはやめておく。"))
    #expect(prompt.components(separatedBy: "この勢いで予定を増やす").count == 2)
    #expect(prompt.contains("- 焦ったけど、目は覚めた。"))
    #expect(!DiaryLogic.buildPrompt("発表を褒められた。", level: .firm).contains("最近の日記"))
}
