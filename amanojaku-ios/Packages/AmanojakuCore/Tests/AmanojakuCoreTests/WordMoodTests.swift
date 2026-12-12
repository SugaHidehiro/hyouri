import Foundation
import Testing
@testable import AmanojakuCore

/// 語だけの判定は、迷う文を飛ばしてよいが、気持ちを逆にしてはいけない。
@Suite struct WordMoodTests {
    static let cases: [(String, Character)] = [
        ("バイト先で新人に教える係になった。", "0"),
        ("うまく説明できなくて落ち込んだ。", "-"),
        ("朝からずっと頭が痛い。", "-"),
        ("薬を飲んだら少し楽になった。", "+"),
        ("友達の誕生日をサプライズで祝った。", "+"),
        ("すごく喜んでくれた。", "+"),
        ("課題の提出を忘れていた。", "-"),
        ("先生にメールで謝った。", "0"),
        ("久しぶりにぐっすり眠れた。", "+"),
        ("電車が遅れて面接に間に合わなかった。", "-"),
        ("コンビニの新作スイーツがおいしかった。", "+"),
        ("また買いたい。", "+"),
        ("部屋の掃除をした。", "0"),
        ("すっきりした。", "+"),
        ("彼氏と喧嘩した。", "-"),
        ("まだ返事がない。", "-"),
        ("レポートが思ったより早く終わった。", "+"),
        ("今日は何もやる気が出なかった。", "-"),
        ("母から野菜が届いた。", "+"),
        ("ありがたい。", "+"),
        ("傘を電車に忘れた。", "-"),
        ("ゼミで質問に答えられた。", "+"),
        ("少し自信がついた。", "+"),
        ("財布を家に置いてきて昼ごはんが食べられなかった。", "-"),
        ("夕焼けがきれいだった。", "+"),
        ("寝坊して一限に出られなかった。", "-"),
        ("新しいイヤホンを買った。", "+"),
        ("音がいい。", "+"),
        ("友達の話を聞いてたら、自分だけ何もしてない気がしてきた。", "-"),
        ("カフェで勉強した。", "0"),
        ("集中できた。", "+"),
        ("スマホを落として画面が割れた。", "-"),
        ("バイトの給料日だった。", "+"),
        ("面接の結果がまだ来ない。", "-"),
        ("不安。", "-"),
        ("猫が膝に乗ってきた。", "+"),
        ("かわいい。", "+"),
        ("発表で噛みまくった。", "-"),
        ("サークルの先輩に褒められた。", "+"),
        ("風邪をひいて一日寝ていた。", "-"),
        ("ずっと探していた本を見つけた。", "+"),
        ("バスに乗り遅れて30分待った。", "-"),
        ("久しぶりに家族でご飯を食べた。", "+"),
        ("楽しかった。", "+"),
        ("英語のテストが全然できなかった。", "-"),
        ("自炊したカレーがうまくできた。", "+"),
        ("友達との約束をドタキャンされた。", "-"),
        ("ジムに行った。", "0"),
        ("汗をかいて気持ちよかった。", "+"),
        ("今日は特に何もなかった。", "0"),
        ("洗濯物を干したら雨が降ってきた。", "-"),
        ("推しの新曲が出た。", "+"),
        ("最高。", "+"),
        ("夜ふかししてしまった。", "-"),
        ("明日がつらい。", "-"),
        ("教授に研究の方向性を認めてもらえた。", "+"),
        ("お気に入りのマグカップを割った。", "-"),
    ]

    @Test func neverReversesMood() {
        for (sentence, sign) in Self.cases {
            let mood = WordMood.mood(of: sentence)
            if sign == "+" { #expect(mood != .negative, "\(sentence)") }
            if sign == "-" { #expect(mood != .positive, "\(sentence)") }
        }
    }

    /// 迷うので何も足さない文（レビューと探りで見つけた、逆にしやすい言い回し）。
    @Test(arguments: [
        "今日は一度も褒められなかった。",
        "合格できませんでした。",
        "楽しかったけど、もう二度と行きたくない。",
        "面接は最悪で、誰の前でも笑ってごまかすしかなかった。",
        "試験に落ちたのに「合格おめでとう」って言われた。",
        "合格したら、家族と祝って食事に行きたい。",
        "失敗せず、できなかった練習も今日は全部やり切った。",
        "待っていたのに、悪い知らせが届いた。",
        "雨が上がって晴れた。",
        "友達が傘を貸してくれた。",
        "風邪が治った。",
        "痛みが引いた。",
        "不安が消えた。",
        "心配してくれた。",
        "ミスなく終わった。",
        "忘れ物を届けてくれた。",
        "雨が止んだ。",
        "熱が下がった。",
        "嫌いな野菜を食べられた。",
        "眠いのに頑張った。",
        "既読がついた。",
        "自己ベストまであと1秒だった。",
        "ずっと不安だったことが終わった。",
        "痛みもなく終わった。",
        "雨だったけど、晴れた気分。",
    ])
    func undecided(_ sentence: String) {
        #expect(WordMood.mood(of: sentence) == nil)
    }

    @Test func undecidedDayDoesNotCallItOrdinary() {
        let original = "会社をクビになった。"
        let reply = ReversalComposer.compose(
            original: original, choices: ReversalComposer.wordChoices(original), level: .firm, undecided: true
        )
        #expect(!reply.diary.contains("ふつう"))
        #expect(!reply.diary.contains("何もない"))
        #expect(ReversalLines.undecidedLines(level: .firm).contains { reply.diary.hasSuffix($0) })
    }

    @Test func picksClearSentences() {
        #expect(WordMood.mood(of: "友達の誕生日をサプライズで祝った。") == .positive)
        #expect(WordMood.mood(of: "電車が遅れて面接に間に合わなかった。") == .negative)
        #expect(WordMood.mood(of: "疲れたけど、楽しかった。") == .positive)
        #expect(WordMood.mood(of: "映画を見て泣いた。") == nil)
        #expect(WordMood.mood(of: "不合格だった。") == .negative)
    }

    @Test func wordChoicesComposeWithoutAI() {
        let original = "ゼミの発表を褒められた。帰りのバスを逃した。"
        let choices = ReversalComposer.wordChoices(original)
        #expect(choices.count == 2)
        let reply = ReversalComposer.compose(original: original, choices: choices, level: .firm, recent: [])
        #expect(reply.diary.hasPrefix("ゼミの発表を褒められた。"))
        #expect(reply.diary.count > original.count)
    }
}

/// 2026-12-12、改行区切りの口語の日記で一文も拾えず、末尾に結びが付くだけだった。
@Test func colloquialDiaryGetsSeveralLines() {
    let diary = "今日は午後に友達の作品の講評をした\nこうやって見るとやっぱり自分って知識もついたし成長したなと思うね\n夜はデッサンの教室行ってきた\n余白って大事だよねって改めて思った\n牛丼のテイクアウトしちゃったし、お酒も買っちゃった……節約しなきゃなのにね……"
    let choices = ReversalComposer.wordChoices(diary)
    #expect(choices.map(\.sentence) == [1, 3, 4])
    #expect(choices.map(\.topic) == [.progress, .progress, .splurge])
    let reply = ReversalComposer.compose(original: diary, choices: choices, level: .firm, undecided: true)
    #expect(reply.items.count == 2)
    #expect(reply.items.map(\.mood) == [.positive, .negative])
    print(reply.diary)
}

@Test(arguments: [
    ("もっと早く寝ればよかった", Remark.Mood.negative), ("課題やらなきゃいけないのにゲームしちゃった", .negative),
    ("服買っちゃった", .negative), ("食べすぎた", .negative), ("悔しい", .negative), ("ついてない", .negative),
    ("レポート提出できた", .positive), ("今日の飲み会、正直ぜんぜん楽しくなかった", .negative), ("前より聞き取れるようになってきた気がする", .positive), ("ずっと欲しかったやつ", .positive),
    ("色の使い方すごく勉強になった", .positive), ("でも財布忘れて払ってもらった……情けない", .negative),
])
func colloquialSentences(_ sentence: String, _ mood: Remark.Mood) {
    #expect(WordMood.mood(of: sentence) == mood)
}

@Test(arguments: [
    "成長してないなあ", "知識がついてない", "気づけばもう夜", "早く終わってほしい", "お金使っちゃったけど後悔はない",
    "反省会した", "今日も最高のタイミングで混むね〜", "走れるようになりたい", "ピンチを乗り越えた", "修理が終わった", "食べすぎなくてよかった", "飲みすぎ注意って言われた",
])
func colloquialUndecided(_ sentence: String) {
    #expect(WordMood.mood(of: sentence) == nil)
}

/// 口語の日記 97 日分（2026-12-12。半分は判定を見せずに Codex が書いた）。取りこぼしはよいが、気持ちを逆にしてはいけない。
@Test func colloquialDiariesNeverFlip() throws {
    let url = try #require(Bundle.module.url(forResource: "colloquial_diaries", withExtension: "json", subdirectory: "Fixtures"))
    let days = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: url))
    var flipped: [String] = [], correct = 0, total = 0
    for day in days {
        for (sentence, label) in zip(day[0].components(separatedBy: "|"), day[1]) {
            total += 1
            let mood = WordMood.mood(of: sentence)
            let got: Character = mood == .positive ? "+" : mood == .negative ? "-" : "0"
            if got == label { correct += 1 } else if got != "0", label != "0" { flipped.append(sentence) }
        }
    }
    #expect(flipped.isEmpty, "\(flipped)")
    #expect(Double(correct) / Double(total) > 0.8, "\(correct)/\(total)")
}
