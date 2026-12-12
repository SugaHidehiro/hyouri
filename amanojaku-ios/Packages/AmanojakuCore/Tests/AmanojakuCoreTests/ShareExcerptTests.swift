import AmanojakuCore
import Testing

struct ShareExcerptTests {
    @Test func groupsConsecutiveAdditionsByOriginalSentence() {
        let source = "ゼミの発表を褒められた。帰りのバスを逃した。"
        let reversed = "ゼミの発表を褒められた。これは素直に喜んでいい。ただ、気が大きくなって次の発表まで引き受けるのはやめておく。帰りのバスを逃した。次が来るまでの20分は、誰にも急かされない時間だった。"
        let candidates = ShareExcerpt.candidates(source: source, reversed: reversed)

        #expect(candidates.map(\.original) == ["ゼミの発表を褒められた。", "帰りのバスを逃した。"])
        #expect(candidates.map(\.addition) == [
            "これは素直に喜んでいい。ただ、気が大きくなって次の発表まで引き受けるのはやめておく。",
            "次が来るまでの20分は、誰にも急かされない時間だった。",
        ])
    }

    @Test func splitsAtLineBreaksAndSentenceEndingsWithoutSharingMarkup() {
        let source = "# 雨が降った\n- **電車**に乗った！？\n> 図書館に着いた?"
        let reversed = "雨が降った\n予備の傘があった！\n電車に乗った！？ 帰りは歩こう!\n図書館に着いた?"
        let candidates = ShareExcerpt.candidates(source: source, reversed: reversed)

        #expect(candidates.map(\.original) == ["雨が降った", "電車に乗った！？"])
        #expect(candidates.map(\.addition) == ["予備の傘があった！", "帰りは歩こう!"])
        #expect(candidates.map(\.separator) == [" ", " "])
    }

    @Test func keepsWholeSentencesWhenDiffMatchesAcrossTheBoundary() {
        let candidates = ShareExcerpt.candidates(
            source: "朝は疲れた。今日は雨が降った。",
            reversed: "朝は疲れた。今日は少し休もう。今日は雨が降った。"
        )

        #expect(candidates.map(\.original) == ["朝は疲れた。"])
        #expect(candidates.map(\.addition) == ["今日は少し休もう。"])
    }

    @Test func excludesUnchangedAndReplacedSentences() {
        let source = "豆を挽いた。旅行は中止になった。"
        #expect(ShareExcerpt.candidates(source: source, reversed: source).isEmpty)
        #expect(ShareExcerpt.candidates(source: source, reversed: "豆を挽いた。自宅で休んだ。").isEmpty)
        #expect(ShareExcerpt.candidates(source: "", reversed: "外に出た。").isEmpty)
    }

    @Test func limitsEachCandidateTo120Characters() {
        let source = "雨だった。"
        let addition = String(repeating: "あ", count: 114) + "。"
        let atLimit = ShareExcerpt.candidates(source: source, reversed: source + addition)

        #expect(atLimit.map(\.addition) == [addition])
        #expect(ShareExcerpt.candidates(source: source, reversed: source + addition + "晴れ。").isEmpty)
    }
}
