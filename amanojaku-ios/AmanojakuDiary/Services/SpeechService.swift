import AVFoundation
import Observation
import Speech

@MainActor @Observable
final class SpeechService {
    private(set) var isRecording = false
    private(set) var volume = 0.0
    private(set) var transcript = ""
    private(set) var errorMessage: String?
    private(set) var permissionDenied = false

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))
    private var startupID: UUID?
    private var segmentID: UUID?
    private var request: AudioRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var restartTask: Task<Void, Never>?
    private var tapInstalled = false
    private var sessionActive = false
    private var finishedText = ""
    private var partial = ""
    private var consecutiveErrors = 0

    func start() async {
        guard !isRecording, startupID == nil else { return }
        errorMessage = nil
        permissionDenied = false
        let id = UUID()
        startupID = id
        defer { if startupID == id { startupID = nil } }

        guard recognizer?.supportsOnDeviceRecognition == true else {
            errorMessage = "この端末では日本語の音声を端末内で認識できません。文字で入力してください。"
            return
        }

        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        guard startupID == id, !Task.isCancelled else { return }
        guard microphoneAllowed else {
            permissionDenied = true
            errorMessage = "設定でマイクの使用を許可してください。"
            return
        }

        let speechAllowed = await Self.requestSpeechAuthorization()
        guard startupID == id, !Task.isCancelled else { return }
        guard speechAllowed else {
            permissionDenied = true
            errorMessage = "設定で音声認識を許可してください。"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            sessionActive = true
            finishedText = ""
            partial = ""
            transcript = ""
            consecutiveErrors = 0
            isRecording = true
            try startSegment()
        } catch {
            stop()
            errorMessage = "音声入力を開始できませんでした。"
        }
    }

    func stop() {
        startupID = nil
        isRecording = false
        restartTask?.cancel()
        restartTask = nil
        closeSegment()
        volume = 0
        if sessionActive {
            sessionActive = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// 音声認識の許可を聞く。返事は裏のスレッドで返るので、メインアクターに縛られない関数の中で受ける。
    /// （画面側のクラスの中でクロージャを書くとメインアクター扱いになり、初めて許可を聞いたときに
    /// Swift 6 の実行時検査で落ちた。2026-12-09、実機のクラッシュログで確認）
    private nonisolated static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func startSegment() throws {
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw RecordingUnavailable()
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw RecordingUnavailable() }

        let id = UUID()
        segmentID = id
        let bufferRequest = SFSpeechAudioBufferRecognitionRequest()
        bufferRequest.requiresOnDeviceRecognition = true
        bufferRequest.shouldReportPartialResults = true
        bufferRequest.taskHint = .dictation
        // 話した日記は翌日に明朝で読み返すので、句読点のない一続きの文にしない（2026-12-12）。
        bufferRequest.addsPunctuation = true
        let audioRequest = AudioRequest(bufferRequest)
        request = audioRequest
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(audioRequest) { [weak self] level in
            Task { @MainActor [weak self] in
                guard self?.segmentID == id else { return }
                self?.volume = level
            }
        })
        tapInstalled = true

        engine.prepare()
        try engine.start()
        recognitionTask = recognizer.recognitionTask(
            with: bufferRequest, resultHandler: Self.makeResultHandler { [weak self] text, final, failed in
                Task { @MainActor [weak self] in
                    guard self?.segmentID == id else { return }
                    self?.receive(text, final: final, failed: failed)
                }
            }
        )
    }

    private func receive(_ text: String?, final: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            partial = text
            transcript = finishedText.isEmpty ? partial : finishedText + "\n" + partial
            consecutiveErrors = 0
        }
        guard final || failed else { return }
        finishedText = transcript
        partial = ""
        closeSegment()
        volume = 0
        consecutiveErrors = failed ? consecutiveErrors + 1 : 0
        guard consecutiveErrors <= 3 else {
            stop()
            errorMessage = "音声入力が止まりました。マイクを押すと再開できます。"
            return
        }
        restartTask = Task { [weak self] in
            if failed { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled, let self, self.isRecording else { return }
            do {
                try self.startSegment()
            } catch {
                self.stop()
                self.errorMessage = "音声入力が止まりました。マイクを押すと再開できます。"
            }
        }
    }

    private func closeSegment() {
        segmentID = nil
        if tapInstalled {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.finish()
        request = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        engine.reset()
    }

    private nonisolated static func makeTap(
        _ request: AudioRequest, report: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            request.append(buffer)
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            let stride = buffer.stride
            var squared = 0.0
            for index in 0..<count {
                let sample = Double(channel[index * stride])
                squared += sample * sample
            }
            let rms = sqrt(squared / Double(count))
            let decibels = 20 * log10(max(0.0001, rms))
            report(max(0, min(1, (decibels + 55) / 55)))
        }
    }

    private nonisolated static func makeResultHandler(
        _ report: @escaping @Sendable (String?, Bool, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            report(result?.bestTranscription.formattedString, result?.isFinal == true, error != nil)
        }
    }

    private struct RecordingUnavailable: Error {}
}

// AVAudioEngine supplies buffers on its audio thread. Finish and append share the same lock.
private final class AudioRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    init(_ request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { request?.append(buffer) }
    }

    func finish() {
        lock.withLock {
            request?.endAudio()
            request = nil
        }
    }
}
