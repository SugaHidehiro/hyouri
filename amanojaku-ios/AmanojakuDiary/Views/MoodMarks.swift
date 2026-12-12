import SwiftUI

/// カレンダーの日付の下に、読んだ日記の気分を小さな印で出す（2026-12-12、顔のように見えて可愛いので残した）。
/// 月の「気分の波」の線グラフも試したが、見せ方が弱く、ユーザーがわざわざ見に行かないので外した。
/// 数や連続は出さない。朱は「！」と未読と書き足しだけに使うので、ここは墨の濃淡だけ。
@MainActor
enum MoodMarks {
    static func label(_ balance: Double?) -> String? {
        guard let balance else { return nil }
        if balance > 0.25 { return "読んだ、浮かれた日" }
        if balance < -0.25 { return "読んだ、落ち込んだ日" }
        return "読んだ、良いことも嫌なこともあった日"
    }

    @ViewBuilder
    static func cellMark(_ balance: Double) -> some View {
        Image(systemName: balance > 0.25 ? "chevron.compact.up" : balance < -0.25 ? "chevron.compact.down" : "minus")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DiaryDesign.quietText)
            .frame(height: 6)
            .accessibilityHidden(true)
    }
}
