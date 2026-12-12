import Foundation

public enum DiaryMarkup {
    public enum LineKind: String, CaseIterable {
        case heading = "# "
        case bullet = "- "
        case quote = "> "
    }

    public struct Span: Equatable {
        public let text: String
        public let isBold: Bool
    }

    public struct Line: Equatable {
        public let kind: LineKind?
        public let spans: [Span]
    }

    public static func lines(_ text: String) -> [Line] {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let kind = LineKind.allCases.first { line.hasPrefix($0.rawValue) }
            let segments = line.dropFirst(kind?.rawValue.count ?? 0).components(separatedBy: "**")
            return (kind: kind, segments: segments)
        }
        let delimiters = parts.reduce(0) { $0 + $1.segments.count - 1 }
        var remaining = delimiters - delimiters % 2
        var isBold = false
        return parts.map { part in
            var spans: [Span] = []
            for (index, segment) in part.segments.enumerated() {
                var content = segment
                if index > 0 {
                    if remaining > 0 {
                        remaining -= 1
                        isBold.toggle()
                    } else {
                        content = "**" + segment
                    }
                }
                if !content.isEmpty || isBold {
                    spans.append(Span(text: content, isBold: isBold))
                }
            }
            return Line(kind: part.kind, spans: spans)
        }
    }

    public static func plainText(_ text: String) -> String {
        var endings = text.lazy.filter(\.isNewline).makeIterator()
        var result = ""
        for line in lines(text) {
            for span in line.spans { result += span.text }
            if let ending = endings.next() { result.append(ending) }
        }
        return result
    }
}

/// 書式つきの日記を、差分の印つきで行ごとに組み立てる。
/// 「見比べる」と「裏返った日記だけを読む」で、元の日記の見出し・箇条書き・引用・太字を保つために使う。
/// 裏返った日記は記号のない平文で返ってくるので、元の日記の平文と差分を取り、
/// 残った文字には元の書式を、書き足された文字には書き足された行の書式を当てる。
public extension DiaryMarkup {
    enum Change: Equatable {
        case same, added, removed
    }

    struct StyledRun: Equatable {
        public var text: String
        public let change: Change
        public let isBold: Bool
    }

    struct StyledLine: Equatable {
        public let kind: LineKind?
        public let runs: [StyledRun]

        public init(kind: LineKind?, runs: [StyledRun]) {
            self.kind = kind
            self.runs = runs
        }

        public var text: String { runs.map(\.text).joined() }
    }

    /// 書式つきの原文を、そのまま行に分ける（差分なし）。
    static func styledLines(_ source: String) -> [StyledLine] {
        lines(source).map { line in
            StyledLine(kind: line.kind, runs: line.spans.map { StyledRun(text: $0.text, change: .same, isBold: $0.isBold) })
        }
    }

    /// 書式つきの原文と、裏返った平文から、差分の印つきの行を作る。
    static func comparisonLines(source: String, reversed: String) -> [StyledLine] {
        let parsed = lines(source)
        // 平文の1文字ずつに、元の行の番号と太字かどうかを持たせる。行の区切りは改行1文字。
        var meta: [(line: Int, isBold: Bool, isNewline: Bool)] = []
        for (index, line) in parsed.enumerated() {
            if index > 0 { meta.append((index - 1, false, true)) }
            for span in line.spans {
                for _ in span.text { meta.append((index, span.isBold, false)) }
            }
        }
        let plain = plainText(source)
        guard meta.count == plain.count else {
            // 想定外（改行の数え方の食い違いなど）。書式を捨てて差分だけを出す。
            return plainComparison(plain: plain, reversed: reversed)
        }

        var result: [StyledLine] = []
        var runs: [StyledRun] = []
        var kind = parsed.first?.kind
        var position = 0

        func append(_ character: Character, _ change: Change, _ isBold: Bool) {
            if let last = runs.last, last.change == change, last.isBold == isBold {
                runs[runs.count - 1].text.append(character)
            } else {
                runs.append(StyledRun(text: String(character), change: change, isBold: isBold))
            }
        }
        func breakLine(next: LineKind?) {
            result.append(StyledLine(kind: kind, runs: runs))
            runs = []
            kind = next
        }

        for segment in DiaryDiff.segments(original: plain, reversed: reversed) {
            switch segment {
            case .same(let value):
                for character in value {
                    let info = meta[position]
                    position += 1
                    if info.isNewline {
                        breakLine(next: parsed[info.line + 1].kind)
                    } else {
                        append(character, .same, info.isBold)
                    }
                }
            case .removed(let value):
                for character in value {
                    let info = meta[position]
                    position += 1
                    // 消えた改行は行をつなげる。消えた文字は元の書式のまま取り消し線で見せる。
                    if !info.isNewline { append(character, .removed, info.isBold) }
                }
            case .added(let value):
                for character in value {
                    // 書き足された改行で始まる行は、元の行の書式を引き継がない。
                    if character.isNewline { breakLine(next: nil) } else { append(character, .added, false) }
                }
            }
        }
        breakLine(next: nil)
        return result
    }

    private static func plainComparison(plain: String, reversed: String) -> [StyledLine] {
        var result: [StyledLine] = []
        var runs: [StyledRun] = []
        for segment in DiaryDiff.segments(original: plain, reversed: reversed) {
            let (value, change): (String, Change) = switch segment {
            case .same(let value): (value, .same)
            case .added(let value): (value, .added)
            case .removed(let value): (value, .removed)
            }
            for character in value {
                if character.isNewline, change != .removed {
                    result.append(StyledLine(kind: nil, runs: runs))
                    runs = []
                } else if !character.isNewline {
                    if let last = runs.last, last.change == change {
                        runs[runs.count - 1].text.append(character)
                    } else {
                        runs.append(StyledRun(text: String(character), change: change, isBold: false))
                    }
                }
            }
        }
        result.append(StyledLine(kind: nil, runs: runs))
        return result
    }
}
