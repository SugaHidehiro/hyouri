public struct ShareExcerpt: Equatable, Sendable {
    public let original: String
    public let separator: String
    public let addition: String

    public static func candidates(source: String, reversed: String) -> [Self] {
        let originals = sentences(in: DiaryMarkup.styledLines(source))
        let comparison = sentences(in: DiaryMarkup.comparisonLines(source: source, reversed: reversed))
        var result: [Self] = []
        var previousIndex: Int?
        var original = ""
        var additions = ""
        var separator = ""

        func finish(before index: Int) {
            // 元の文が飛んでいれば、書き足しがどの出来事のものか確定できない。
            guard let previousIndex, previousIndex + 1 == index, !additions.isEmpty else { return }
            guard original.count + separator.count + additions.count <= 120 else { return }
            result.append(Self(original: original, separator: separator, addition: additions))
        }

        for sentence in comparison {
            let start = (previousIndex ?? -1) + 1
            // 句点のない文には、裏返すときに「。」を補っている。
            // 同じ語で始まる文は、文字単位の差分が文の境をまたぐことがある。
            if sentence.hasUnchanged,
               let index = originals[start...].firstIndex(where: { $0.text == sentence.text || $0.text + "。" == sentence.text }) {
                finish(before: index)
                previousIndex = index
                original = sentence.text
                additions = ""
                separator = ""
            } else if previousIndex != nil, sentence.hasAddition {
                if additions.isEmpty {
                    separator = sentence.separator
                } else {
                    additions += sentence.separator
                }
                additions += sentence.text
            } else {
                previousIndex = nil
                additions = ""
            }
        }
        finish(before: originals.count)
        return result
    }

    private struct Sentence {
        var text = ""
        var separator = ""
        var hasUnchanged = false
        var hasAddition = false
    }

    private static func sentences(in lines: [DiaryMarkup.StyledLine]) -> [Sentence] {
        let endings = "。！？!?"
        var result: [Sentence] = []
        var sentence = Sentence()
        var ended = false

        func finishSentence() {
            while sentence.text.last?.isWhitespace == true { sentence.text.removeLast() }
            if sentence.hasUnchanged || sentence.hasAddition { result.append(sentence) }
            sentence = Sentence()
            ended = false
        }

        for line in lines {
            for run in line.runs where run.change != .removed {
                for character in run.text {
                    let isEnding = endings.contains(character)
                    if ended && !isEnding { finishSentence() }
                    if sentence.text.isEmpty && character.isWhitespace {
                        sentence.separator = " "
                        continue
                    }
                    sentence.text.append(character)
                    if !isEnding && !character.isWhitespace {
                        sentence.hasUnchanged = sentence.hasUnchanged || run.change == .same
                        sentence.hasAddition = sentence.hasAddition || run.change == .added
                    }
                    ended = isEnding
                }
            }
            finishSentence()
            sentence.separator = " "
        }
        return result
    }
}
