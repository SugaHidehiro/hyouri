import AmanojakuCore
import Foundation
import Testing

struct DiaryExportTests {
    @Test func markdownPreservesTextAndOrdersByLocalDay() {
        let timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let older = Date(timeIntervalSince1970: 86_399)
        let newer = older.addingTimeInterval(86_400)
        let markdown = DiaryExport.markdown([
            .init(day: newer, original: "雨が降った。", reversed: "早く帰って休めた。"),
            .init(day: older, original: "**晴れた。**\n- 散歩した。", reversed: nil),
        ], timeZone: timeZone)

        #expect(markdown == """
        # 1970-01-02

        **晴れた。**
        - 散歩した。

        # 1970-01-03

        雨が降った。

        ## 裏返った日記

        早く帰って休めた。
        """)
    }

    @Test func emptyExport() {
        #expect(DiaryExport.markdown([], timeZone: .gmt).isEmpty)
    }
}
