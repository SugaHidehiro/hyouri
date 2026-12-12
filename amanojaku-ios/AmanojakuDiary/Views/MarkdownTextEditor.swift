import SwiftUI
import UIKit

/// 書式を見ながら書ける本文の入力欄。
/// 記号は消さずに薄く残し（Bear や iA Writer と同じ考え方）、見出しは大きく、太字は太く、
/// 箇条書きと引用は読むときと同じ字下げで見せる。保存するのは記号つきの文字列のまま。
/// SwiftUI の TextEditor は String のままでは文字ごとの見た目を変えられないため、UITextView を使う。
struct MarkdownTextEditor: UIViewRepresentable {
    @Binding var text: String
    /// UTF-16 の範囲（UITextView の selectedRange と同じ）。書式バーが使う。
    @Binding var selection: NSRange
    @Binding var isFocused: Bool
    var isEditable = true
    /// 空欄のときの問いかけ。画面では重ね書きで見せ、VoiceOver にはヒントとして読ませる。
    var hint: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 5, bottom: 8, right: 5)
        view.delegate = context.coordinator
        view.textStorage.delegate = context.coordinator
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.accessibilityIdentifier = "diary-editor"
        view.accessibilityLabel = "日記の本文"
        context.coordinator.styler = MarkdownStyler(typeSize: typeSize)
        view.typingAttributes = context.coordinator.styler.baseAttributes
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.styler.typeSize != typeSize {
            coordinator.styler = MarkdownStyler(typeSize: typeSize)
            coordinator.restyle(view.textStorage)
        }
        view.isEditable = isEditable
        view.accessibilityHint = text.isEmpty ? hint : nil
        if view.text != text {
            coordinator.isApplyingBinding = true
            view.text = text
            coordinator.isApplyingBinding = false
        }
        let length = (view.text as NSString).length
        let clamped = NSRange(
            location: min(selection.location, length),
            length: min(selection.length, max(0, length - min(selection.location, length)))
        )
        if view.selectedRange != clamped {
            coordinator.isApplyingBinding = true
            view.selectedRange = clamped
            coordinator.isApplyingBinding = false
        }
        view.typingAttributes = coordinator.styler.typingAttributes(in: view.textStorage, at: clamped.location)
        if isFocused, !view.isFirstResponder, view.window != nil {
            DispatchQueue.main.async { view.becomeFirstResponder() }
        } else if !isFocused, view.isFirstResponder {
            DispatchQueue.main.async { view.resignFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, @preconcurrency NSTextStorageDelegate {
        var parent: MarkdownTextEditor
        var styler = MarkdownStyler(typeSize: .large)
        var isApplyingBinding = false

        init(_ parent: MarkdownTextEditor) { self.parent = parent }

        func textStorage(
            _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions,
            range editedRange: NSRange, changeInLength delta: Int
        ) {
            guard editedMask.contains(.editedCharacters) else { return }
            restyle(textStorage)
        }

        func restyle(_ storage: NSTextStorage) {
            styler.apply(to: storage)
        }

        func textViewDidChange(_ view: UITextView) {
            guard !isApplyingBinding else { return }
            parent.text = view.text
            parent.selection = view.selectedRange
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            guard !isApplyingBinding else { return }
            if parent.selection != view.selectedRange { parent.selection = view.selectedRange }
            view.typingAttributes = styler.typingAttributes(in: view.textStorage, at: view.selectedRange.location)
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }
    }
}

/// 記号つきの本文に、書式の見た目を当てる。読む画面（DiaryMarkupText）と同じ書体と大きさにそろえる。
@MainActor
struct MarkdownStyler {
    let typeSize: DynamicTypeSize
    let body: UIFont
    let bold: UIFont
    let heading: UIFont

    init(typeSize: DynamicTypeSize) {
        self.typeSize = typeSize
        body = DiaryDesign.bodyFont(.body, typeSize: typeSize)
        bold = DiaryDesign.emphasisUIFont(.body, typeSize: typeSize)
        heading = DiaryDesign.displayUIFont(.title2, typeSize: typeSize)
    }

    private func paragraph(indent: CGFloat = 0, font: UIFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = font.pointSize * 0.95
        style.headIndent = indent
        return style
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: body, .foregroundColor: UIColor.label, .kern: 0.7, .paragraphStyle: paragraph(font: body)]
    }

    private var markerColor: UIColor { .tertiaryLabel }

    /// 入力位置の行が見出しなら、これから打つ文字も見出しの大きさで出す（打った直後に大きさが跳ねないように）。
    func typingAttributes(in storage: NSTextStorage, at location: Int) -> [NSAttributedString.Key: Any] {
        let string = storage.string as NSString
        guard string.length > 0 else { return baseAttributes }
        let line = string.lineRange(for: NSRange(location: min(location, string.length), length: 0))
        let text = string.substring(with: line)
        var attributes = baseAttributes
        if text.hasPrefix("# ") {
            attributes[.font] = heading
            attributes[.paragraphStyle] = paragraph(font: heading)
        } else if text.hasPrefix("> ") {
            attributes[.foregroundColor] = UIColor.secondaryLabel
        }
        return attributes
    }

    func apply(to storage: NSTextStorage) {
        let string = storage.string as NSString
        let whole = NSRange(location: 0, length: string.length)
        storage.setAttributes(baseAttributes, range: whole)
        guard string.length > 0 else { return }

        string.enumerateSubstrings(in: whole, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = string.substring(with: lineRange)
            let prefix = NSRange(location: lineRange.location, length: min(2, lineRange.length))
            let rest = NSRange(location: lineRange.location + prefix.length, length: lineRange.length - prefix.length)
            let markerWidth = ("- " as NSString).size(withAttributes: [.font: body, .kern: 0.7]).width
            if line.hasPrefix("# ") {
                storage.addAttributes([.font: heading, .paragraphStyle: paragraph(font: heading)], range: lineRange)
                storage.addAttribute(.foregroundColor, value: markerColor, range: prefix)
            } else if line.hasPrefix("- ") {
                // 箇条書きと引用の記号は意味を持つので、# や ** より濃くする。
                storage.addAttribute(.paragraphStyle, value: paragraph(indent: markerWidth, font: body), range: lineRange)
                storage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: prefix)
            } else if line.hasPrefix("> ") {
                storage.addAttribute(.paragraphStyle, value: paragraph(indent: markerWidth, font: body), range: lineRange)
                storage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: prefix)
                storage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: rest)
            }
        }

        // 太字：** で囲まれた所。読む画面と同じく、組になった ** だけを太字にする（片側だけの ** はそのまま）。
        var markers: [Int] = []
        var search = NSRange(location: 0, length: string.length)
        while true {
            let found = string.range(of: "**", options: [], range: search)
            guard found.location != NSNotFound else { break }
            markers.append(found.location)
            let next = found.location + 2
            search = NSRange(location: next, length: string.length - next)
        }
        if markers.count % 2 == 1 { markers.removeLast() }
        for pair in stride(from: 0, to: markers.count, by: 2) {
            let open = markers[pair], close = markers[pair + 1]
            let inner = NSRange(location: open + 2, length: close - open - 2)
            if inner.length > 0 {
                storage.enumerateAttribute(.font, in: inner) { value, range, _ in
                    let current = value as? UIFont
                    let emphasis = current == heading
                        ? DiaryDesign.emphasisUIFont(.title2, typeSize: typeSize) : bold
                    storage.addAttribute(.font, value: emphasis, range: range)
                }
            }
            storage.addAttribute(.foregroundColor, value: markerColor, range: NSRange(location: open, length: 2))
            storage.addAttribute(.foregroundColor, value: markerColor, range: NSRange(location: close, length: 2))
        }
    }
}
