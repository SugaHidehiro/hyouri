#if DEBUG
import AmanojakuCore
import Foundation

enum DemoDiaries {
    private struct Sample {
        let text: String
        let reply: ReplyPayload
        var unopened = false
    }

    private struct Event {
        let original: String
        let reversed: String
        let remark: Remark

        init(_ original: String, _ mood: Remark.Mood, _ response: String, _ reply: String, rewrites: Bool = false) {
            self.original = original
            reversed = rewrites ? response : original + response
            remark = Remark(quote: original, mood: mood, reply: reply)
        }
    }

    @MainActor
    static func entries(excluding occupiedDays: Set<Date>, now: Date) throws -> [Entry] {
        let calendar = Calendar.current
        let today = DiaryLogic.diaryDay(for: now, calendar: calendar)
        let encoder = JSONEncoder()
        return try samples.enumerated().compactMap { index, sample in
            guard let day = calendar.date(byAdding: .day, value: -(index + 1), to: today),
                  !occupiedDays.contains(day),
                  let writtenAt = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day)
            else { return nil }

            let openAt = DiaryLogic.nextOpeningTime(savedAt: writtenAt, hour: 21, minute: 0, calendar: calendar)
            let entry = Entry(day: day, text: sample.text)
            entry.createdAt = writtenAt
            entry.updatedAt = writtenAt
            entry.sealedAt = writtenAt
            entry.openAt = openAt
            entry.openedAt = sample.unopened ? nil : openAt
            entry.replyState = sample.reply.skipped ? .skipped : .ready
            entry.replyData = try encoder.encode(sample.reply)
            // 実機でアプリを開き直しても、配達通知の対象にしない。
            entry.deliveryDismissed = true
            return entry
        }
    }

    private static func diary(_ paragraphs: [Event]..., unopened: Bool = false) -> Sample {
        let original = paragraphs.map { $0.map(\.original).joined() }.joined(separator: "\n\n")
        let reversed = paragraphs.map { $0.map(\.reversed).joined() }.joined(separator: "\n\n")
        return Sample(
            text: original,
            reply: ReplyPayload(skipped: false, note: "", items: paragraphs.flatMap { $0.map(\.remark) }, diary: reversed),
            unopened: unopened
        )
    }

    // 昨日から順に2週間分。未開封の2件は、挿入する時刻にかかわらず配達済みの日に置く。
    private static let samples: [Sample] = [
        diary([
            .init("研究室の帰りに寄った八百屋で、みかんが安く買えた。", .positive,
                  "袋で買ったから、傷む前に食べきろう。", "安く買えても、腐らせたら割高だぞ。")
        ]),
        diary([
            .init("朝から研究室で実験したけど、昨日と同じ条件のはずなのに、グラフの山が一つ消えていた。どこから見直せばいいか分からず、午前中が終わった。", .negative,
                  "朝から研究室で実験した。昨日と同じ条件のつもりだったけど、グラフの山が一つ消えていた。昨日のノートに室温を書いていなかったことに気づいた。次はそこから確認できる。", "山が一つなら、まずその前後に絞って見直せるぞ。", rewrites: true)
        ], [
            .init("昼は友達と学食に行った。窓際の席が空いていて、ごはんを食べながら先週見た映画の話ができた。", .positive,
                  "話が盛り上がると映画を観たつもりになりがちだから、帰ったら自分が覚えている場面も書いておきたい。", "友達の感想に引っ張られる前に、自分のも書いとけ。")
        ], [
            .init("夕方に輪講の担当を終えた。前の晩に描き直した図で、式の意味が分かりやすくなったと言ってもらえた。", .positive,
                  "図がない状態でも説明できるか、明日もう一度やってみよう。", "図を褒められたなら、次は図なしで説明してみろよ。")
        ], [
            .init("帰ってスープを温め直したら、鍋底にじゃがいもを焦がしてしまった。夕飯のあとまで台所が焦げ臭かった。", .negative,
                  "帰ってスープを温め直したら、鍋底にじゃがいもを焦がしてしまった。次は最初から弱火にしておけばよさそうだ。", "鍋ごと駄目になったわけじゃないし、次は弱火でいける。", rewrites: true)
        ]),
        diary([
            .init("バイトの帰りに雨が降り出して、駅に着くころには靴下が濡れていた。", .negative,
                  "帰り道でよかった。家に着けばすぐ履き替えられる。", "行きじゃなくてよかったな。帰ったらすぐ替えとけ。")
        ], unopened: true),
        diary([
            .init("放ったらかしだったシャツのボタンを付け直した。", .positive,
                  "ついでに、隣のボタンも緩んでいないか見ておこう。", "せっかく針を出したなら隣のボタンも見とけ。")
        ]),
        diary([
            .init("研究室に着いてから、読みかけの論文を家に置いてきたことに気づいた。", .negative,
                  "読みかけの論文は家で読むことにして、研究室では溜めていた測定データを整理した。", "論文は帰れば読めるし、今日はデータ整理でいいだろ。", rewrites: true)
        ], [
            .init("昼に売店へ行ったら、おにぎりが売り切れていた。", .negative,
                  "少し歩いて食堂まで行ったら、前から気になっていた定食を食べられた。", "たまには売店から足を延ばしてみろってことだな。")
        ]),
        diary([
            .init("友達が余ったりんごをくれた。", .positive,
                  "もらうばかりにならないように、今度は私がおすそ分けしよう。", "次に何か余ったら、お前からも持っていけよ。")
        ], unopened: true),
        Sample(
            text: "実家から、飼っていた猫が死んだと連絡が来た。いつも寝ていた座布団を思い出した。",
            reply: ReplyPayload(skipped: true, note: "今日は、思い出したことをそのまま書いておくだけでいいよ。", items: [], diary: "")
        ),
        diary([
            .init("図書館で借りた本を読んだら、調べたかった測り方が載っていた。", .positive,
                  "見つけただけで安心せず、自分の実験にも使える条件か確かめよう。", "載ってた測り方がそのまま使えるかは別だぞ。")
        ], [
            .init("夕方、雪を避けて急いだら、階段で転んで膝を打った。", .negative,
                  "手をつけたし、膝も歩ける程度で済んだ。明日は手袋をして、手すりを持とう。", "歩けてるなら、今日は膝を休ませとけ。")
        ], [
            .init("夜は冷蔵庫に残っていた白菜で餃子を作った。皮が足りるか心配だったけど、具も皮もぴったり使い切れた。", .positive,
                  "うまくいったうちに、今日の分量を残しておこう。", "ぴったりだったなら分量をメモしとけよ。")
        ]),
        diary([
            .init("帰りのバスの暖房が強くて、着くまでずっとのぼせそうだった。", .negative,
                  "降りたときの冷たい空気は、今朝より気持ちよかった。", "外に出た瞬間だけは気持ちよかっただろ。")
        ]),
        diary([
            .init("バイト先でレジの締めが一度で合って、定時に帰れた。", .positive,
                  "慣れてきたときこそ数え間違えそうだし、次も同じ順に確認しよう。", "一度で合ったからって、次に確認を飛ばすなよ。")
        ]),
        diary([
            .init("洗濯物を干した直後に雨が降ってきた。", .negative,
                  "家を出る前に雨に気づいて、洗濯物が濡れる前に取り込めた。", "出先で気づくよりずっといいだろ。", rewrites: true)
        ], [
            .init("夜に友達から電話が来て、久しぶりに四十分くらい話した。", .positive,
                  "待っているだけだとまた間が空くし、今度はこっちから電話しよう。", "楽しかったなら次は自分からかけろよ。")
        ]),
        diary([
            .init("買ったばかりの傘を教室に置き忘れた。", .negative,
                  "気づいたのが学内でよかった。明日の朝いちばんに取りに行ける。", "置いた場所が分かってるなら、なくしたとはまだ言わないぞ。")
        ]),
        diary([
            .init("研究室の窓を開けたら空気が冷たくて、昼食のあとの眠気がさめた。", .positive,
                  "そのまま開けておくと手がかじかむから、次も数分で閉めよう。", "眠気がさめたら閉めろよ。今度は手が冷えるぞ。")
        ], [
            .init("コンビニで買った牛乳を袋に入れ忘れ、途中で店まで戻った。", .negative,
                  "店の前にいた友達とばったり会って、途中まで一緒に帰れた。", "取りに戻った分、友達と帰れたんだからいいじゃん。")
        ]),
        diary([
            .init("修論の下書きを読み返したら、一ページ分の説明が重複していた。", .negative,
                  "修論の下書きを読み返して、重複していた説明を一ページ削った。結論までの道筋が前より見えやすくなった。", "提出前に一ページも縮められたなら得したな。", rewrites: true)
        ])
    ]
}
#endif
