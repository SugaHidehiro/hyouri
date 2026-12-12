import FoundationModels
import SwiftUI
import SwiftData
import AmanojakuCore
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(DiaryService.self) private var diaryService
    @State private var apiKey = ""
    @State private var keySaved = false
    @State private var showingDeleteConfirmation = false
    @State private var errorMessage: String?
    @State private var showingGeminiConsent = false
    @Query(sort: \Entry.day, order: .reverse) private var entries: [Entry]

    #if DEBUG
    @State private var showingDeleteDemoConfirmation = false
    private var latestSealedEntry: Entry? { entries.first { $0.sealedAt != nil } }
    private var nextSealedEntry: Entry? { entries.first { $0.isSealed(at: .now) } }
    #endif

    var body: some View {
        NavigationStack {
            Form {
                Section("裏返し方") {
                    Picker("強さ", selection: Binding(
                        get: { diaryService.level },
                        set: { diaryService.level = $0 }
                    )) {
                        ForEach(Level.allCases) { level in
                            Text(level.label).tag(level)
                        }
                    }
                    Text(example(for: diaryService.level))
                        .diaryBodyTypography()
                        .foregroundStyle(.secondary)
                    DatePicker("届く時刻", selection: openingTime, displayedComponents: .hourAndMinute)
                }

                Section {
                    Picker("裏返す場所", selection: Binding(
                        get: { diaryService.replySource },
                        set: selectReplySource
                    )) {
                        ForEach(ReplySource.allCases) { source in
                            Text(source.label).tag(source)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("reply-source")
                    if diaryService.replySource == .gemini && !diaryService.geminiConsent {
                        Button("Gemini の利用に同意する") { selectReplySource(.gemini) }
                    }
                    if diaryService.replySource == .gemini && (!diaryService.geminiConsent || !keySaved) {
                        Text("同意と APIキーの保存が済むまでは、この iPhone の中で裏返します。")
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(DiaryDesign.quietText)
                    }
                } header: {
                    Text("裏返す場所")
                } footer: {
                    replySourceNote
                }

                if diaryService.replySource == .gemini {
                Section("Gemini API") {
                    SecureField(
                        "APIキー", text: $apiKey,
                        prompt: Text(keySaved ? "保存済み" : "APIキー").foregroundColor(.secondary)
                    )
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { saveKey() }
                        .accessibilityLabel(keySaved ? "APIキー、保存済み" : "APIキー")
                    if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("APIキーを保存") { saveKey() }
                            .fontWeight(.semibold)
                    }
                    if let reason = diaryService.geminiFallbackReason {
                        Text("前回は Gemini に届かなかったので、この iPhone の中で裏返しました。\(reason)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !keySaved {
                        Button {
                            openURL(URL(string: "https://aistudio.google.com/apikey")!)
                        } label: {
                            // 色を朱以外で使わないので、外へ飛ぶことは矢印で示す。
                            HStack {
                                Text("APIキーを取る（Google AI Studio）")
                                Spacer(minLength: 8)
                                Image(systemName: "arrow.up.right").foregroundStyle(DiaryDesign.quietText)
                                    .accessibilityHidden(true)
                            }
                        }
                        LabeledContent("モデル", value: "APIキーを入れると選べます")
                            .accessibilityIdentifier("model-key-required")
                    } else if diaryService.modelsLoading {
                        ProgressView("モデルを取得しています")
                    } else {
                        Picker("モデル", selection: Binding(
                            get: { diaryService.modelName },
                            set: { diaryService.modelName = $0 }
                        )) {
                            ForEach(diaryService.models) { model in
                                Text(model.displayName).tag(model.name)
                            }
                        }
                        .disabled(diaryService.models.isEmpty)
                    }
                    if keySaved {
                        Button("モデル一覧を再取得") {
                            Task { await diaryService.loadModels() }
                        }
                        if let error = diaryService.modelsError {
                            Text(error).foregroundStyle(.secondary)
                        }
                    }
                }

                }

                dataSection

                #if DEBUG
                Section("デモ") {
                    Button("いますぐ届ける") { reopenNow() }
                        .disabled(nextSealedEntry == nil)
                    Button("5秒後に通知を試す") { testNotification() }
                        .disabled(latestSealedEntry == nil)
                    Button("ダミーの日記を入れる") {
                        do {
                            try diaryService.insertDemoDiaries(in: modelContext)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    Button("ダミーの日記を消す", role: .destructive) {
                        showingDeleteDemoConfirmation = true
                    }
                    .disabled(!entries.contains { diaryService.isDemoDiary($0) })
                }
                #endif
                if diaryService.notificationsDenied || diaryService.notificationError != nil {
                    Section("通知") {
                        if diaryService.notificationsDenied {
                            Button("通知の設定を開く") { openSystemSettings() }
                        }
                        if let notificationError = diaryService.notificationError {
                            Text(notificationError).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // 貼ったキーを保存せずに閉じると、Gemini に届かないまま端末の中で裏返ってしまう。
                    Button("完了") { saveKey(); dismiss() }
                }
            }
            .confirmationDialog("すべてのデータを消しますか？", isPresented: $showingDeleteConfirmation) {
                Button("日記と設定をすべて消す", role: .destructive) {
                    do {
                        try diaryService.deleteAll(in: modelContext)
                        apiKey = ""
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            } message: {
                Text("日記、予約した通知、APIキーを削除します。")
            }
            #if DEBUG
            .confirmationDialog("ダミーの日記を消しますか？", isPresented: $showingDeleteDemoConfirmation) {
                Button("削除する", role: .destructive) {
                    do {
                        try diaryService.deleteDemoDiaries(in: modelContext)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
            #endif
            .alert(DiaryService.geminiConsentTitle, isPresented: $showingGeminiConsent) {
                Button("同意して使う") { diaryService.acceptGeminiConsent(in: modelContext) }
                Button("送らずに、このiPhoneの中で裏返す", role: .cancel) { diaryService.declineGeminiConsent(in: modelContext) }
            } message: {
                Text(DiaryService.geminiConsentMessage)
            }
            .alert("操作できませんでした", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("閉じる", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "もう一度お試しください")
            }
            .task {
                keySaved = !((try? diaryService.apiKey()) ?? "").isEmpty
                if keySaved && diaryService.models.isEmpty && !diaryService.modelsLoading {
                    await diaryService.loadModels()
                }
            }
        }
    }

    private func selectReplySource(_ source: ReplySource) {
        if source == .gemini && !diaryService.geminiConsent {
            if diaryService.replySource == .gemini { diaryService.offeredGeminiConsent = true }
            showingGeminiConsent = true
        } else {
            diaryService.replySource = source
        }
    }

    private var openingTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(
                    year: 2000, month: 1, day: 1,
                    hour: diaryService.openingHour, minute: diaryService.openingMinute
                )) ?? .now
            },
            set: { date in
                let time = Calendar.current.dateComponents([.hour, .minute], from: date)
                diaryService.openingHour = time.hour ?? DiaryService.defaultOpeningHour
                diaryService.openingMinute = time.minute ?? 0
            }
        )
    }

    /// 選んだ場所で、日記がどこへ行くかを書く。端末の中を選べないときは、その理由を出す。
    @ViewBuilder
    private var replySourceNote: some View {
        if diaryService.replySource == .onDevice, case .unavailable(.appleIntelligenceNotEnabled) = SystemLanguageModel.default.availability {
            Text("設定アプリで Apple Intelligence をオンにすると、日記に合う言葉を選びやすくなります。")
        }
    }

    private var dataNote: String {
        let sending = diaryService.replySource == .gemini && diaryService.geminiConsent
            ? "裏返すときだけ、本文を Google の Gemini に送ります。"
            : "本文は外に送りません。"
        return "日記の本文はこのiPhoneに保存します。\(sending)"
    }

    private var dataSection: some View {
        Section("データ") {
            Text(dataNote)
            ShareLink(item: exportFile, preview: SharePreview("hyouri.md")) {
                Label("日記を書き出す", systemImage: "square.and.arrow.up")
            }
            .disabled(entries.isEmpty)
            Button("すべてのデータを消す", role: .destructive) {
                showingDeleteConfirmation = true
            }
        }
    }

    private var exportFile: DiaryMarkdownFile {
        DiaryMarkdownFile(diaries: entries.map { entry in
            let reply = entry.reply
            return DiaryExport.Diary(day: entry.day, original: entry.text, reversed: reply?.skipped == false ? reply?.diary : nil)
        }, timeZone: .current)
    }

    private func example(for level: Level) -> String {
        switch level {
        case .soft: "素直に嬉しい。今夜はこのまま、早めに寝る。"
        case .firm: "これは素直に喜んでいい。ただ、気が大きくなって何か引き受けるのは、一晩寝てからにする。"
        case .full: "はいはい、えらい。えらいので、今夜は何も引き受けずに寝る。"
        }
    }

    private func saveKey() {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try diaryService.saveAPIKey(apiKey)
            apiKey = ""
            keySaved = true
            Task { await diaryService.loadModels() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if DEBUG
    private func reopenNow() {
        guard let entry = nextSealedEntry else { return }
        do {
            try diaryService.reopenNow(entry, in: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func testNotification() {
        guard let entry = latestSealedEntry else { return }
        Task {
            do {
                try await diaryService.testNotification(entry, in: modelContext)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    #endif

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private struct DiaryMarkdownFile: Transferable {
    let diaries: [DiaryExport.Diary]
    let timeZone: TimeZone

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText) { value in
            let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appending(path: "hyouri.md")
            let markdown = DiaryExport.markdown(value.diaries, timeZone: value.timeZone)
            try Data(markdown.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            return SentTransferredFile(file)
        }
    }
}
