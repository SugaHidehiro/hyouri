import AmanojakuCore
import Testing

struct DiaryDiffTests {
    @Test func sameDiary() {
        let diary = "雨だった。\n家で本を読んだ。"
        #expect(DiaryDiff.segments(original: diary, reversed: diary) == [.same(diary)])
    }

    @Test func addition() {
        #expect(DiaryDiff.segments(original: "雨だった。", reversed: "雨だった。\n傘があった。") == [
            .same("雨だった。"), .added("\n傘があった。")
        ])
    }

    @Test func replacement() {
        #expect(DiaryDiff.segments(original: "空は青かった。", reversed: "空は赤かった。") == [
            .same("空は"), .removed("青"), .added("赤"), .same("かった。")
        ])
    }

    @Test func emptyDiary() {
        #expect(DiaryDiff.segments(original: "", reversed: "").isEmpty)
        #expect(DiaryDiff.segments(original: "", reversed: "雨。") == [.added("雨。")])
        #expect(DiaryDiff.segments(original: "雨。", reversed: "") == [.removed("雨。")])
    }

    @Test func absorbsShortMatchesBetweenChanges() {
        #expect(DiaryDiff.segments(original: "朝は雨、夜は雪。", reversed: "朝も晴、夜も曇。") == [
            .same("朝"), .removed("は雨、夜は雪"), .added("も晴、夜も曇"), .same("。")
        ])
        #expect(DiaryDiff.segments(original: "雨、雪。", reversed: "晴、曇。") == [
            .removed("雨、雪"), .added("晴、曇"), .same("。")
        ])
        #expect(DiaryDiff.segments(original: "雨のち雪。", reversed: "晴のち雪、のち曇。") == [
            .removed("雨"), .added("晴"), .same("のち雪"), .added("、のち曇"), .same("。")
        ])
    }
}
