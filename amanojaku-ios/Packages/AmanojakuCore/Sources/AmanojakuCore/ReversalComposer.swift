import Foundation

/// 日記を文に分け、AI が選んだ種類に合わせて一言を差し込む。ここは AI を使わない。
public enum ReversalComposer {
    public struct Choice: Equatable, Sendable {
        public let sentence: Int
        public let topic: ReversalTopic

        public init(sentence: Int, topic: ReversalTopic) {
            self.sentence = sentence
            self.topic = topic
        }
    }

    /// 原文を、つなげると元に戻る文の並びに分ける。文末の記号や空行は前の文に付ける。
    /// かぎ括弧の中では切らない（「うれしい！」と言った、の途中に一言が入ってしまうため）。
    public static func sentences(_ text: String) -> [String] {
        let pairs: [Character: Character] = ["「": "」", "『": "』", "（": "）", "(": ")"]
        let characters = Array(text)
        var result: [String] = []
        var current = ""
        var closing: Character?
        func flush() {
            guard !current.isEmpty else { return }
            let isFragment = !current.contains { $0.isLetter || $0.isNumber }
            let isBlank = current.allSatisfy(\.isWhitespace)
            if let last = result.last, isBlank || (isFragment && last.last?.isNewline != true) {
                result[result.count - 1] += current
            } else {
                result.append(current)
            }
            current = ""
        }
        for (index, character) in characters.enumerated() {
            current.append(character)
            if character.isNewline {
                closing = nil
                flush()
            } else if let mark = closing {
                if character == mark { closing = nil }
            } else if let mark = pairs[character],
                      characters[(index + 1)...].prefix(while: { !$0.isNewline }).contains(mark) {
                closing = mark
            } else if "。！？!?".contains(character) {
                flush()
            }
        }
        flush()
        return result
    }

    /// 書き足す場所を選ぶ。同じ気持ちの文が続く間は話の途中なので、その終わりに1つだけ足す。
    /// 多いと日記がくどくなるので、短い日記は2つ、長い日記は3つまで。同じ種類は1度だけ。
    public static func select(_ choices: [Choice], sentenceCount: Int) -> [Choice] {
        var runs: [[Choice]] = []
        for choice in choices.sorted(by: { $0.sentence < $1.sentence }) {
            if let last = runs.last?.last, last.sentence + 1 == choice.sentence, last.topic.mood == choice.topic.mood {
                runs[runs.count - 1].append(choice)
            } else {
                runs.append([choice])
            }
        }
        // 1つのまとまりからは、いちばん優先する種類を1つ。「その他」はどんな日にも当てはまる言葉なので最後。
        func rank(_ topic: ReversalTopic) -> Int { priority.firstIndex(of: topic) ?? priority.count }
        func isSpecific(_ choice: Choice) -> Bool { ![.good, .bad].contains(choice.topic) }
        let candidates = runs.compactMap { run -> Choice? in
            guard let best = run.map(\.topic).min(by: { rank($0) < rank($1) }) else { return nil }
            return run.last { $0.topic == best }
        }
        let limit = sentenceCount <= 4 ? 2 : 3
        var picked: [Choice] = []
        func add(_ choice: Choice) {
            guard picked.count < limit, !picked.contains(where: { $0.topic == choice.topic }) else { return }
            picked.append(choice)
        }
        // 良いことと嫌なことの両方があれば、両方から選ぶ。
        let ranked = candidates.filter(isSpecific) + candidates.filter { !isSpecific($0) }
        for mood in [Remark.Mood.positive, .negative] {
            if let first = ranked.first(where: { $0.topic.mood == mood }) { add(first) }
        }
        ranked.forEach(add)
        return picked.sorted { $0.sentence < $1.sentence }
    }

    /// AI を使わずに、語だけで書き足す場所を選ぶ。迷う文には何も足さない。
    public static func wordChoices(_ original: String) -> [Choice] {
        sentences(original).enumerated().compactMap { index, sentence in
            guard let mood = WordMood.mood(of: sentence) else { return nil }
            let topic = ReversalTopic.detect(in: sentence, mood: mood) ?? (mood == .positive ? .good : .bad)
            return Choice(sentence: index, topic: topic)
        }
    }

    /// 気持ちが強く出る種類ほど先。
    private static let priority: [ReversalTopic] = [
        .praise, .love, .people, .kindness, .progress, .fun, .luck, .shopping, .food,
        .compare, .relation, .lonely, .stuck, .mistake, .splurge, .lost, .idle, .tired, .unlucky
    ]

    /// - Parameter recent: 最近使った一言。新しい順。同じ言葉が続かないように使う。
    public static func compose(
        original: String, choices: [Choice], level: Level, recent: [String] = [], undecided: Bool = false
    ) -> ReplyPayload {
        let sentences = sentences(original)
        guard !sentences.isEmpty else { return ReplyPayload(skipped: false, note: "", items: [], diary: original) }
        var chosen = select(choices.filter { sentences.indices.contains($0.sentence) }, sentenceCount: sentences.count)
        // 予定や作業を並べただけの日記は、AI が1文だけ「その他」と答えることがある。決めつけず、何もない日として扱う。
        if sentences.count >= 3, choices.count * 2 < sentences.count,
           choices.allSatisfy({ [.good, .bad].contains($0.topic) }) { chosen = [] }
        if chosen.isEmpty { chosen = [Choice(sentence: sentences.count - 1, topic: .plain)] }

        var used = recent
        var output = sentences
        var items: [Remark] = []
        // 語で選んで何も読み取れなかった日は、「ふつうの日だった」と決めつけない。
        let lastResort = undecided && choices.isEmpty
        for choice in chosen {
            let lines = lastResort ? ReversalLines.undecidedLines(level: level) : ReversalLines.lines(for: choice.topic, level: level)
            let line = pick(lines, avoiding: used, seed: original)
            used.insert(line, at: 0)
            let sentence = sentences[choice.sentence]
            let body = String(sentence.reversed().drop { $0.isWhitespace }.reversed())
            let ending = String(sentence.dropFirst(body.count))
            let closed = body.last.map { "笑w".contains($0) || ($0 != "、" && !$0.isLetter && !$0.isNumber) } ?? true
            output[choice.sentence] = body + (closed ? "" : "。") + line + ending
            items.append(Remark(
                quote: body.trimmingCharacters(in: .whitespaces), mood: choice.topic.mood, reply: line
            ))
        }
        return ReplyPayload(skipped: false, note: "", items: items, diary: output.joined())
    }

    /// まだ使っていない言葉を先に、無ければいちばん昔に使った言葉を選ぶ。
    private static func pick(_ lines: [String], avoiding used: [String], seed: String) -> String {
        let fresh = lines.filter { !used.contains($0) }
        if !fresh.isEmpty {
            let value = seed.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1.value) }
            return fresh[Int(value % UInt64(fresh.count))]
        }
        return lines.max { (used.firstIndex(of: $0) ?? 0) < (used.firstIndex(of: $1) ?? 0) } ?? lines[0]
    }
}
