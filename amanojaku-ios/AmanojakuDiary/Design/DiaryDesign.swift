import CoreText
import SwiftUI
import UIKit

@MainActor
enum DiaryDesign {
    // hyouri のブランド色。ライト #CC2214（紙の地 5.2:1）、ダーク #FF4D3D（黒の地 6.4:1）。ロゴ・アイコンと同じ。
    static let vermillion = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            UIColor(red: 1, green: 0x4D / 255, blue: 0x3D / 255, alpha: 1)
        } else {
            UIColor(red: 0xCC / 255, green: 0x22 / 255, blue: 0x14 / 255, alpha: 1)
        }
    })
    // ダークでは 0.15 だと黒に沈んで書き足しが見分けにくかった（2026-12-12 HIG レビュー）。
    static let additionHighlight = Color(uiColor: UIColor { traits in
        UIColor(DiaryDesign.vermillion).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.3 : 0.15)
    })
    // 見比べるで、あまのじゃくが手を付けなかった所。.secondary だと明朝の細い線で薄すぎた。
    static let unchangedText = Color.primary.opacity(0.72)
    /// 補助の文字。.secondary は紙の地で小さい文字のコントラストが足りなかった（Xcode のアクセシビリティ監査、2026-12-12）。
    static let quietText = Color.primary.opacity(0.72)
    private static let bodyFonts = mincho(
        latin: "Newsreader16pt-Regular", japanese: "ShipporiMincho-Regular"
    )
    private static let displayFonts = mincho(
        latin: "NewsreaderRoman-SemiBold", japanese: "ShipporiMincho-SemiBold"
    )
    static let fade = Animation.easeInOut(duration: 0.20)
    static let spring = Animation.spring(response: 0.40, dampingFraction: 0.79)
    static let sealDuration = Duration.milliseconds(330)

    static func motion(reduce: Bool) -> Animation { reduce ? fade : spring }
    /// 矢印で日記を送るとき。指でめくる速さに近い、少しゆっくりした動き。
    static func pageTurn(reduce: Bool) -> Animation {
        reduce ? fade : .spring(response: 0.55, dampingFraction: 0.86)
    }

    static func bodyFont(_ style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> UIFont {
        scaledFont(bodyFonts, style: style, typeSize: typeSize, weight: .regular)
    }

    static func displayFont(_ style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> Font {
        Font(displayUIFont(style, typeSize: typeSize) as CTFont)
    }

    /// 本文中の太字。明朝の SemiBold は Regular との差が小さく目立たなかったので、
    /// 和文の本の強調と同じく太いゴシック（ヒラギノ角ゴ W6）にする。
    static func emphasisUIFont(_ style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> UIFont {
        let gothic = UIFont(name: "HiraginoSans-W6", size: 17)?.fontDescriptor
        return scaledFont(gothic, style: style, typeSize: typeSize, weight: .semibold)
    }

    static func emphasisFont(_ style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> Font {
        Font(emphasisUIFont(style, typeSize: typeSize) as CTFont)
    }

    static func displayUIFont(_ style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> UIFont {
        scaledFont(displayFonts, style: style, typeSize: typeSize, weight: .semibold)
    }

    private static func mincho(latin: String, japanese: String) -> UIFontDescriptor? {
        guard let latin = UIFont(name: latin, size: 17),
              let japanese = UIFont(name: japanese, size: 17) else { return nil }
        return latin.fontDescriptor.addingAttributes([
            .cascadeList: [japanese.fontDescriptor],
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: kNumberCaseType,
                UIFontDescriptor.FeatureKey.selector: kUpperCaseNumbersSelector
            ]]
        ])
    }

    private static func scaledFont(
        _ descriptor: UIFontDescriptor?, style: UIFont.TextStyle, typeSize: DynamicTypeSize, weight: UIFont.Weight
    ) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: standard).pointSize
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        let base = UIFont(
            descriptor: descriptor ?? system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor,
            size: size
        )
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base, compatibleWith: traits)
    }

    #if DEBUG
    static func verifyFonts() {
        let fonts = [
            (bodyFont(.body, typeSize: .large), ["Newsreader16pt-Regular", "ShipporiMincho-Regular"]),
            (scaledFont(displayFonts, style: .largeTitle, typeSize: .large, weight: .semibold),
             ["NewsreaderRoman-SemiBold", "ShipporiMincho-SemiBold"])
        ]
        for (font, expected) in fonts {
            let sample = NSAttributedString(string: "Diary 21時", attributes: [.font: font])
            let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(sample)) as! [CTRun]
            let names = runs.map { run in
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let runFont = attributes[kCTFontAttributeName] as! CTFont
                return CTFontCopyPostScriptName(runFont) as String
            }
            assert(names == expected, "日記のフォントが一致しません: \(names)")
        }
    }
    #endif
}

private struct DiaryBodyTypography: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let style: UIFont.TextStyle

    func body(content: Content) -> some View {
        let font = DiaryDesign.bodyFont(style, typeSize: typeSize)
        content
            .font(Font(font as CTFont))
            .lineSpacing(font.pointSize * 0.95)
            .tracking(0.7)
    }
}

extension View {
    func diaryBodyTypography(_ style: UIFont.TextStyle = .body) -> some View {
        modifier(DiaryBodyTypography(style: style))
    }
}

/// 日記の前後送りとカレンダーの月送りで共通の、控えめな矢印。
/// どちらも主な操作は左右のスワイプなので、色も大きさも本文より下げ、見出しの両脇に置く。
struct PageChevron: View {
    let isPrevious: Bool
    let label: String
    var value: String = ""
    let action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) {
                Image(systemName: isPrevious ? "chevron.backward" : "chevron.forward")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(value)
        } else {
            // 端でも見出しが中央からずれないよう、場所だけ取っておく。
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
    }
}
