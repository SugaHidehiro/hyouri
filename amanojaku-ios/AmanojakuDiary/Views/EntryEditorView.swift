import AmanojakuCore
import ImageIO
import PhotosUI
import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

struct EntryEditorView: View {
    let startRecording: Bool
    let recordingRequest: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(DiaryService.self) private var diaryService
    @State private var entry: Entry?
    @State private var day: Date
    @State private var speech = SpeechService()
    @State private var startedInitialRecording = false
    @State private var editingText = false
    @State private var text: String
    @State private var selection = NSRange(location: 0, length: 0)
    @State private var photos: [Data]
    @State private var showingPhotoPicker = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var photoImportFailed = false
    @State private var textBeforeSpeech = ""
    @State private var isSealing = false
    @State private var sealed = false
    @State private var errorMessage: String?
    @State private var confirmingReseal = false
    @State private var confirmingDraftSave = false
    @State private var confirmingKeep = false
    @State private var freshCharacters = 0
    @State private var freshOpacity = 1.0

    private static let photoLimit = 4

    private struct DraftContent: Equatable {
        let text: String
        let photos: [Data]
    }

    init(entry: Entry?, startRecording: Bool, recordingRequest: UUID? = nil) {
        _entry = State(initialValue: entry)
        _day = State(initialValue: entry?.day ?? DiaryLogic.diaryDay(for: .now))
        self.startRecording = startRecording
        self.recordingRequest = recordingRequest
        _text = State(initialValue: entry?.editingText ?? entry?.text ?? "")
        _photos = State(initialValue: entry?.photos ?? [])
    }

    private var canSaveText: Bool {
        !isSealing && photoSelection.isEmpty &&
            !DiaryMarkup.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasChanges: Bool { text != (entry?.text ?? "") || photos != (entry?.photos ?? []) }

    private var hasReversedDiary: Bool {
        guard let reply = entry?.reply, !reply.skipped else { return false }
        return !reply.diary.isEmpty
    }

    private var title: String {
        guard day != DiaryLogic.diaryDay(for: .now) else { return "今日の日記" }
        return day.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP")))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if !editingText {
                    MicrophoneButton(isRecording: speech.isRecording, volume: speech.volume) {
                        toggleRecording()
                    }
                    .padding(.top, 24)
                }

                if let message = speech.errorMessage {
                    VStack(spacing: 8) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if speech.permissionDenied {
                            Button("設定を開く") {
                                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        // 書式バーはキーボードを出して書いているときだけ（キーボードの上）。
                        // 話して書くのが主なので、ふだんは写真を添える小さなボタンだけにする。
                        VStack(alignment: .leading, spacing: 8) {
                            diaryCard
                            if !photos.isEmpty || (!speech.isRecording && !editingText) {
                                HStack(spacing: 8) {
                                    if !photos.isEmpty { photoThumbnails }
                                    if !speech.isRecording && !editingText && photos.count < Self.photoLimit {
                                        addPhotoButton
                                    }
                                }
                            }
                        }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .scaleEffect(isSealing && !reduceMotion ? 0.14 : 1)
                            .offset(y: isSealing && !reduceMotion ? max(0, geometry.size.height / 2 - 50) : 0)
                            .opacity(isSealing ? 0 : 1)
                        if isSealing {
                            SealAnimationView(sealed: sealed)
                                .frame(maxWidth: .infinity, minHeight: 92)
                                .transition(.opacity)
                        }
                    }
                }

                Button {
                    if entry?.needsResealConfirmation == true ||
                        (entry?.sealedAt != nil && (hasChanges || hasReversedDiary)) {
                        confirmingReseal = true
                    } else {
                        seal()
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text("裏返して届ける")
                            .font(.headline)
                        Text("\(deliveryLabel)に届きます")
                            .font(.subheadline)
                            .opacity(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .primaryButtonText()
                }
                .buttonStyle(.borderedProminent)
                .tint(.primary)
                .disabled(!canSaveText)
                .accessibilityIdentifier("seal-and-deliver")

                // 明るく言い換えられたくない夜のために、裏返さずに残せるようにする（ペルソナ体験シミュレーション）。
                // 普通の夜の邪魔にならないよう、主ボタンの下に文字だけで置く。
                // 灰色の文字だと押せないように見えたので、文字色は本文と同じにして、主ボタンとは大きさと地の有無で分ける。
                Button("裏返さずに保存") {
                    if hasReversedDiary {
                        speech.stop()
                        confirmingKeep = true
                    } else {
                        keep()
                    }
                }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
                    .tint(.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(!canSaveText)
                    .accessibilityIdentifier("keep-without-reversal")
            }
            .padding(.horizontal)
            .padding(.bottom, 4)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if editingText && !speech.isRecording {
                    formatBar
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .photosPicker(
                isPresented: $showingPhotoPicker, selection: $photoSelection,
                maxSelectionCount: max(1, Self.photoLimit - photos.count),
                selectionBehavior: .ordered, matching: .images
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { close() }
                        .disabled(isSealing || !photoSelection.isEmpty)
                }
                if editingText {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完了") { editingText = false }
                    }
                }
            }
            .confirmationDialog("裏返し直しますか？", isPresented: $confirmingReseal, titleVisibility: .visible) {
                Button("裏返し直す") { seal() }
            } message: {
                Text("直した本文で、裏返した日記を作り直します。")
            }
            .confirmationDialog("直した内容を保存しますか？", isPresented: $confirmingDraftSave, titleVisibility: .visible) {
                Button("直す前のまま閉じる", role: .destructive) { discardEditing() }
                Button("下書きとして保存") { saveAndClose() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                if hasReversedDiary && text != entry?.text {
                    Text("下書きにすると、裏返った日記は消えます。")
                }
            }
            .confirmationDialog("裏返った日記を消して保存しますか？", isPresented: $confirmingKeep, titleVisibility: .visible) {
                Button("裏返さずに保存", role: .destructive) { keep() }
                Button("キャンセル", role: .cancel) {}
            }
            .alert("日記を保存できませんでした", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("閉じる", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "もう一度お試しください")
            }
            .alert("写真を読み込めませんでした", isPresented: $photoImportFailed) {
                Button("閉じる", role: .cancel) {}
            }
            .sensoryFeedback(.selection, trigger: speech.isRecording)
            .sensoryFeedback(.success, trigger: sealed)
            .interactiveDismissDisabled()
            .onAppear {
                #if DEBUG
                if DemoLaunch.mockGemini { return }
                #endif
                if startRecording && !startedInitialRecording {
                    startedInitialRecording = true
                    toggleRecording()
                }
            }
            .onChange(of: recordingRequest) { _, _ in
                if !isSealing && !speech.isRecording { toggleRecording() }
            }
            .onChange(of: speech.transcript) { previous, transcript in
                let separator = textBeforeSpeech.isEmpty || transcript.isEmpty ? "" : "\n"
                let common = zip(previous, transcript).prefix { $0.0 == $0.1 }.count
                freshCharacters = transcript.count - common
                freshOpacity = 0.15
                text = textBeforeSpeech + separator + transcript
                selection = NSRange(location: (text as NSString).length, length: 0)
            }
            .task(id: photoSelection) { await importPhotos(photoSelection) }
            .task(id: DraftContent(text: text, photos: photos)) {
                guard hasChanges || entry?.editingText != nil else { return }
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                autosave()
            }
            .task(id: text) {
                guard speech.isRecording, freshCharacters > 0 else { return }
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled else { return }
                withAnimation(DiaryDesign.fade) { freshOpacity = 1 }
            }
            .onDisappear { speech.stop() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { speech.stop() }
                if phase == .inactive || phase == .background { autosave() }
            }
        }
    }

    @ViewBuilder
    private var diaryCard: some View {
        Group {
            if speech.isRecording {
                ScrollViewReader { scroll in
                    ScrollView {
                        let settled = markupPreview(String(text.dropLast(freshCharacters)))
                        let fresh = Text(String(text.suffix(freshCharacters))).customAttribute(FreshSpeech())
                        Text("\(settled)\(fresh)")
                            .textRenderer(SpeechAppearance(progress: freshOpacity, reduceMotion: reduceMotion))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("transcript-end")
                    }
                    .onChange(of: text) { _, _ in scroll.scrollTo("transcript-end") }
                }
                .padding(14)
            } else {
                MarkdownTextEditor(text: $text, selection: $selection, isFocused: $editingText, isEditable: !isSealing,
                                   hint: "\(promptQuestion)一言だけでも大丈夫です。")
                    .padding(10)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty { emptyPrompt }
                    }
            }
        }
        .diaryBodyTypography()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var formatBar: some View {
        HStack(spacing: 4) {
            formatButton("見出し", symbol: "number") { toggleLinePrefix(.heading) }
            formatButton("太字", symbol: "bold") { insertBold() }
            formatButton("箇条書き", symbol: "list.bullet") { toggleLinePrefix(.bullet) }
            formatButton("引用", symbol: "quote.opening") { toggleLinePrefix(.quote) }
            formatButton("写真", symbol: "photo") { showingPhotoPicker = true }
                .disabled(photos.count >= Self.photoLimit || !photoSelection.isEmpty)
        }
        .buttonStyle(.borderless)
        .disabled(isSealing)
    }

    private var addPhotoButton: some View {
        Button { showingPhotoPicker = true } label: {
            Label(photos.isEmpty ? "写真を添える" : "追加", systemImage: "photo.badge.plus")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .disabled(isSealing || !photoSelection.isEmpty)
        .accessibilityLabel("写真を添える")
        .accessibilityIdentifier("add-photo")
    }

    private func formatButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    /// 書式バーの操作。範囲は UTF-16（UITextView と同じ）で扱う。
    private func insertBold() {
        let string = text as NSString
        let range = clamped(selection, in: string)
        let selected = string.substring(with: range)
        text = string.replacingCharacters(in: range, with: "**\(selected)**")
        setSelection(NSRange(location: range.location + 2, length: range.length))
    }

    private func toggleLinePrefix(_ kind: DiaryMarkup.LineKind) {
        let string = text as NSString
        let range = clamped(selection, in: string)
        let lineStart = string.lineRange(for: NSRange(location: range.location, length: 0)).location
        let prefix = kind.rawValue
        let prefixLength = (prefix as NSString).length
        let line = string.substring(from: lineStart)
        if line.hasPrefix(prefix) {
            text = string.replacingCharacters(in: NSRange(location: lineStart, length: prefixLength), with: "")
            let location = max(lineStart, range.location - prefixLength)
            setSelection(NSRange(location: location, length: range.length))
        } else {
            // ほかの行頭の記号が付いていれば置き換える（見出しの行を箇条書きにする、など）。
            let other = DiaryMarkup.LineKind.allCases.first { line.hasPrefix($0.rawValue) }
            let removed = other.map { ($0.rawValue as NSString).length } ?? 0
            text = string.replacingCharacters(in: NSRange(location: lineStart, length: removed), with: prefix)
            setSelection(NSRange(location: range.location - removed + prefixLength, length: range.length))
        }
    }

    private func clamped(_ range: NSRange, in string: NSString) -> NSRange {
        let location = min(range.location, string.length)
        return NSRange(location: location, length: min(range.length, string.length - location))
    }

    private func setSelection(_ range: NSRange) {
        selection = range
        editingText = true
    }

    /// 録音中の表示。書く欄と同じく、記号は薄く残して見出し・太字・引用を見た目に出す。
    private func markupPreview(_ source: String) -> Text {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let heading = DiaryDesign.displayFont(.title2, typeSize: typeSize)
        let bold = DiaryDesign.emphasisFont(.body, typeSize: typeSize)
        return lines.indices.reduce(Text("")) { result, index in
            var line = lines[index]
            var parts = Text("")
            let kind = DiaryMarkup.LineKind.allCases.first { line.hasPrefix($0.rawValue) }
            if let kind {
                parts = Text(kind.rawValue).foregroundStyle(kind == .heading ? .tertiary : .secondary)
                line.removeFirst(kind.rawValue.count)
            }
            let pieces = line.components(separatedBy: "**")
            let pairs = (pieces.count - 1) / 2 * 2
            for (offset, piece) in pieces.enumerated() {
                if offset > 0 {
                    parts = parts + Text("**").foregroundStyle(offset <= pairs ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                }
                var part = Text(piece)
                if offset % 2 == 1, offset <= pairs { part = part.font(bold) }
                if kind == .heading { part = part.font(heading) }
                if kind == .quote { part = part.foregroundStyle(.secondary) }
                parts = parts + part
            }
            return index == 0 ? parts : result + Text("\n") + parts
        }
    }


    private var photoThumbnails: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(photos.indices, id: \.self) { index in
                    DiaryPhotoThumbnail(data: photos[index], size: 64)
                        .overlay(alignment: .topTrailing) {
                            Button { photos.remove(at: index) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.75))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("写真\(index + 1)を削除")
                        }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        var failed = false
        for item in items {
            guard photos.count < Self.photoLimit else { break }
            let original = try? await item.loadTransferable(type: Data.self)
            let jpeg = await Self.preparePhoto(original)
            guard !Task.isCancelled else { return }
            if let jpeg {
                photos.append(jpeg)
            } else {
                failed = true
            }
        }
        photoImportFailed = failed
        photoSelection = []
    }

    private nonisolated static func preparePhoto(_ data: Data?) async -> Data? {
        guard let data, let image = diaryPhotoImage(data, maxPixelSize: 2048) else { return nil }
        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? jpeg as Data : nil
    }

    /// 主ボタンに添える届く時刻。封をする処理と同じ計算で、「明日 21:00」のように書く。
    private var deliveryLabel: String {
        let calendar = Calendar.current
        let day = entry?.day ?? DiaryLogic.diaryDay(for: .now)
        let earliest = calendar.date(byAdding: .day, value: 1, to: day) ?? .now
        let openAt = DiaryLogic.nextOpeningTime(
            savedAt: max(.now, earliest.addingTimeInterval(-1)),
            hour: diaryService.openingHour, minute: diaryService.openingMinute, calendar: calendar
        )
        let time = String(format: "%d:%02d", diaryService.openingHour, diaryService.openingMinute)
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now),
           calendar.isDate(openAt, inSameDayAs: tomorrow) { return "明日 \(time) " }
        if calendar.isDate(openAt, inSameDayAs: .now) { return "今日 \(time) " }
        return openAt.formatted(.dateTime.month().day()) + " \(time) "
    }

    /// 空欄のとき、何を話せばいいか迷う夜のための問い。日ごとに一つ選ぶ。押すと録音を始める。
    private var promptQuestion: String {
        let questions = [
            "今日、覚えておきたい場面は？",
            "今日いちばん長く考えていたことは？",
            "今日、ちょっと嫌だったことは？",
            "今日、思わず笑ったことは？",
            "今日食べたもので、覚えているものは？",
            "今日、誰と話した？",
            "今日、予定どおりにいかなかったことは？"
        ]
        let day = Calendar.current.ordinality(of: .day, in: .era, for: entry?.day ?? .now) ?? 0
        return questions[day % questions.count]
    }

    private var emptyPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(promptQuestion)
                .foregroundStyle(DiaryDesign.quietText)
                .fixedSize(horizontal: false, vertical: true)
            Text("一言だけでも大丈夫です。")
                .font(.subheadline)
                .foregroundStyle(DiaryDesign.quietText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 18)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func toggleRecording() {
        if speech.isRecording {
            speech.stop()
            return
        }
        editingText = false
        textBeforeSpeech = text
        Task { await speech.start() }
    }

    private func seal() {
        speech.stop()
        editingText = false
        do {
            try diaryService.seal(entry: entry, day: day, text: text, photos: photos, in: modelContext)
            withAnimation(DiaryDesign.motion(reduce: reduceMotion)) {
                isSealing = true
            }
            Task {
                try? await Task.sleep(for: DiaryDesign.sealDuration)
                withAnimation(DiaryDesign.motion(reduce: reduceMotion)) {
                    sealed = true
                }
                try? await Task.sleep(for: .milliseconds(250))
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func keep() {
        speech.stop()
        editingText = false
        do {
            try diaryService.keep(entry: entry, day: day, text: text, photos: photos, in: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func close() {
        speech.stop()
        if !hasChanges {
            discardEditing()
        } else if entry?.sealedAt != nil {
            confirmingDraftSave = true
        } else if saveUnsealedDraft() {
            dismiss()
        }
    }

    @discardableResult
    private func saveUnsealedDraft() -> Bool {
        guard !isSealing, entry?.sealedAt == nil, hasChanges,
              entry != nil || !photos.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
        return saveDraft()
    }

    private func autosave() {
        if let entry, entry.sealedAt != nil {
            // 届けた日記は、直している途中の文だけを取っておく。
            guard !isSealing else { return }
            try? diaryService.keepEditing(text == entry.text ? nil : text, for: entry, in: modelContext)
        } else {
            saveUnsealedDraft()
        }
    }

    private func discardEditing() {
        if let entry { try? diaryService.keepEditing(nil, for: entry, in: modelContext) }
        dismiss()
    }

    private func saveAndClose() {
        if saveDraft() { dismiss() }
    }

    private func saveDraft() -> Bool {
        do {
            entry = try diaryService.saveDraft(entry: entry, day: day, text: text, photos: photos, in: modelContext)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

struct DiaryPhotoThumbnail: View {
    let data: Data
    let size: CGFloat
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 10))
        .task(id: data) {
            image = diaryPhotoImage(data, maxPixelSize: Int(size * displayScale * 2))
        }
    }
}

private func diaryPhotoImage(_ data: Data, maxPixelSize: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ] as CFDictionary
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
}

private struct FreshSpeech: TextAttribute {}

private struct SpeechAppearance: TextRenderer {
    var progress: Double
    let reduceMotion: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                var layer = context
                if run[FreshSpeech.self] != nil {
                    layer.opacity = progress
                    if !reduceMotion { layer.addFilter(.blur(radius: (1 - progress) * 7)) }
                }
                layer.draw(run)
            }
        }
    }
}

private struct MicrophoneButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isRecording: Bool
    let volume: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(.primary.opacity(isRecording ? (reduceMotion ? 0.25 : 0.4) : 0), lineWidth: 2)
                    .frame(width: 100 + (reduceMotion ? 0 : volume * 52), height: 100 + (reduceMotion ? 0 : volume * 52))
                Circle()
                    .fill(.primary)
                    .frame(width: 88, height: 88)
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.title)
                    .foregroundStyle(Color(.systemBackground))
            }
            .frame(width: 160, height: 160)
            .animation(DiaryDesign.fade, value: isRecording)
            .animation(reduceMotion ? DiaryDesign.fade : .spring(response: 0.25, dampingFraction: 0.7), value: volume)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "音声入力を止める" : "音声入力を始める")
        .frame(minWidth: 44, minHeight: 44)
    }
}

private struct SealAnimationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sealed: Bool

    var body: some View {
        ZStack {
            Image(systemName: sealed ? "envelope.fill" : "envelope.open")
                .font(.system(size: 72))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            if sealed {
                Circle()
                    .fill(DiaryDesign.vermillion)
                    .frame(width: 22, height: 22)
                    .offset(y: 10)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .accessibilityLabel(sealed ? "届ける準備ができました" : "届ける準備をしています")
    }
}
