import AmanojakuCore
import SwiftUI

/// 日記の本文を書式つきで見せる。書いた日記・見比べる・裏返った日記の3通りで同じ組み方を使う。
/// 見比べるでは、開封した直後だけ、消えた所に線が引かれ、書き足された所が順に現れる。
struct DiaryMarkupText: View {
    enum Mode {
        /// 書いた日記。差分の印は付けない。
        case original
        /// 見比べる。残った所は少し淡く、書き足しは朱の下地、消えた所は取り消し線。
        case comparison
        /// 裏返った日記だけ。消えた所は出さず、書き足しも印を付けない。
        case reversed
    }

    let lines: [DiaryMarkup.StyledLine]
    let mode: Mode
    var reveal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var lineGap = 19
    @State private var progress: Double

    private final class Comparison {
        let lines: [DiaryMarkup.StyledLine]

        init(_ lines: [DiaryMarkup.StyledLine]) { self.lines = lines }
    }

    private static let comparisons: NSCache<NSArray, Comparison> = {
        let cache = NSCache<NSArray, Comparison>()
        cache.countLimit = 24
        return cache
    }()

    init(source: String, mode: Mode = .original) {
        self.init(lines: DiaryMarkup.styledLines(source), mode: mode)
    }

    init(source: String, reversed: String, mode: Mode, reveal: Bool = false) {
        let key = [source, reversed] as NSArray
        let comparison: Comparison
        if let cached = Self.comparisons.object(forKey: key) {
            comparison = cached
        } else {
            comparison = Comparison(DiaryMarkup.comparisonLines(source: source, reversed: reversed))
            Self.comparisons.setObject(comparison, forKey: key)
        }
        self.init(lines: comparison.lines, mode: mode, reveal: reveal)
    }

    private init(lines: [DiaryMarkup.StyledLine], mode: Mode, reveal: Bool = false) {
        self.lines = mode == .reversed ? lines.map { line in
            DiaryMarkup.StyledLine(kind: line.kind, runs: line.runs.filter { $0.change != .removed })
        } : lines
        self.mode = mode
        self.reveal = mode == .comparison && reveal
        _progress = State(initialValue: mode == .comparison && reveal ? 0 : 1)
    }

    private func addedCount(_ line: DiaryMarkup.StyledLine) -> Int {
        mode == .comparison ? line.runs.filter { $0.change == .added }.reduce(0) { $0 + $1.text.count } : 0
    }

    var body: some View {
        let counts = lines.map(addedCount)
        let total = counts.reduce(0, +)
        Group {
            if lines.allSatisfy({ $0.kind == nil }) {
                // 行の書式がなければ、1つの文として組む（改行と行間は本文と同じ）。
                lines.indices.reduce(Text("")) { text, index in
                    index == 0 ? text + lineText(lines[index]) : text + Text("\n") + lineText(lines[index])
                }
                .textRenderer(renderer(offset: 0, total: total))
            } else {
                VStack(alignment: .leading, spacing: lineGap) {
                    ForEach(lines.indices, id: \.self) { index in
                        lineView(lines[index])
                            .textRenderer(renderer(offset: counts[..<index].reduce(0, +), total: total))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .task {
            guard reveal, progress < 1 else { return }
            if reduceMotion {
                progress = 1
                return
            }
            // 裏返しが着地してから書き始める。文字数が多くても2.4秒で終える。
            let duration = min(2.4, max(1.2, 0.6 + Double(total) * 0.018))
            withAnimation(.linear(duration: duration).delay(0.25)) { progress = 1 }
        }
    }

    private func renderer(offset: Int, total: Int) -> DiffRevealRenderer {
        DiffRevealRenderer(
            progress: progress, highlight: DiaryDesign.additionHighlight, strike: DiaryDesign.unchangedText,
            addedOffset: offset, addedTotal: total
        )
    }

    private func lineText(_ line: DiaryMarkup.StyledLine) -> Text {
        let style: UIFont.TextStyle = line.kind == .heading ? .title1 : .title3
        let heading = DiaryDesign.displayFont(style, typeSize: typeSize)
        let bold = DiaryDesign.emphasisFont(style, typeSize: typeSize)
        guard !line.runs.isEmpty else { return Text(" ") }
        return line.runs.reduce(Text("")) { text, run in
            var part = Text(run.text)
            if line.kind == .heading {
                part = part.font(run.isBold ? DiaryDesign.emphasisFont(style, typeSize: typeSize) : heading)
            } else if run.isBold {
                part = part.font(bold)
            }
            switch (mode, run.change) {
            case (.comparison, .same):
                part = part.foregroundStyle(DiaryDesign.unchangedText)
            case (.comparison, .added):
                part = part.foregroundStyle(.primary).customAttribute(DiffAdded())
            case (.comparison, .removed):
                part = part.foregroundStyle(DiaryDesign.unchangedText).customAttribute(DiffRemoved())
            default:
                break
            }
            return text + part
        }
    }

    @ViewBuilder
    private func lineView(_ line: DiaryMarkup.StyledLine) -> some View {
        let content = lineText(line)
        switch line.kind {
        case .heading:
            content.accessibilityAddTraits(.isHeader)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("・").accessibilityHidden(true)
                content
            }
            .padding(.leading, 8)
        case .quote:
            content
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Capsule().fill(.secondary.opacity(0.45)).frame(width: 2.5)
                }
        case nil:
            content.accessibilityHidden(line.runs.isEmpty)
        }
    }
}

struct DiffAdded: TextAttribute {}
struct DiffRemoved: TextAttribute {}

/// 書き足しの下地・文字、消えた所の取り消し線を自前で描く。progress が 1 なら静止した最終の見た目。
struct DiffRevealRenderer: TextRenderer {
    var progress: Double
    var highlight: Color
    var strike: Color
    /// 行ごとに分けて描くとき、この行より前に書き足された文字の数と、全体の数。
    /// 画面全体で一続きに順に現れるようにする。nil ならこの文の中だけで数える。
    var addedOffset = 0
    var addedTotal: Int? = nil

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// 0〜strikeEnd で取り消し線を引き、そのあと書き足しを順に出す。
    private let strikeEnd = 0.18
    private let fade = 0.10

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let total = addedTotal ?? layout.reduce(0) { sum, line in
            sum + line.reduce(0) { $0 + ($1[DiffAdded.self] == nil ? 0 : $1.count) }
        }
        var index = addedOffset
        for line in layout {
            for run in line {
                if run[DiffAdded.self] != nil {
                    for slice in run {
                        let start = strikeEnd + (1 - strikeEnd - fade) * Double(index) / Double(max(1, total - 1))
                        let ink = clamp((progress - start) / fade)
                        let paint = clamp((progress - start + 0.04) / fade)
                        var rect = slice.typographicBounds.rect
                        rect.size.width *= paint
                        if paint > 0 { context.fill(Path(rect), with: .color(highlight)) }
                        if ink > 0 {
                            var copy = context
                            copy.opacity = ink
                            if ink < 1 {
                                copy.addFilter(.blur(radius: (1 - ink) * 4))
                                copy.translateBy(x: 0, y: (1 - ink) * 4)
                            }
                            copy.draw(slice)
                        }
                        index += 1
                    }
                } else if run[DiffRemoved.self] != nil {
                    context.draw(run)
                    let drawn = clamp(progress / strikeEnd)
                    guard drawn > 0 else { continue }
                    let bounds = run.typographicBounds
                    let y = bounds.rect.minY + bounds.ascent * 0.62
                    var path = Path()
                    path.move(to: CGPoint(x: bounds.rect.minX, y: y))
                    path.addLine(to: CGPoint(x: bounds.rect.minX + bounds.rect.width * drawn, y: y))
                    context.stroke(path, with: .color(strike), lineWidth: 1.2)
                } else {
                    context.draw(run)
                }
            }
        }
    }

    private func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
}
