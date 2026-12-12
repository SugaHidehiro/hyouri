import SwiftUI

struct OnboardingView: View {
    @Environment(DiaryService.self) private var diaryService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let complete: () -> Void

    private static let sample = "ゼミの発表を褒められた。帰りのバスを逃した。"
    private static let reversedSample = "ゼミの発表を褒められた。これは素直に喜んでいい。ただ、気が大きくなって何か引き受けるのは、一晩寝てからにする。帰りのバスを逃した。間が悪かった。こういう日は、明日がふつうなだけで少し嬉しい。"

    @State private var showingSetup = false
    @State private var apiKey = ""
    @State private var errorMessage: String?
    @State private var isTurning = false
    @State private var isReversed = false
    @State private var shakePulse = 0
    @State private var openingPulse = 0
    @State private var landPulse = 0
    @State private var turnAngle = 0.0
    @State private var landScale = 1.0

    private var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Group {
            if showingSetup {
                // どの iPhone でも Gemini を先に勧める。端末内モデルは一言を書くと意味の通らない文が多く、
                // 日記に合わせて書き直せるのは Gemini だけだった（2026-12-12、体験をプライバシーより優先すると決めた）。
                setupPage
            } else {
                samplePage
            }
        }
        .interactiveDismissDisabled()
        .alert("APIキーを保存できませんでした", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("閉じる", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "もう一度お試しください")
        }
    }

    private var samplePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image("Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 36)
                    .accessibilityLabel("hyouri")
                Text("書いた日記が、次の日の夜に裏返る")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                samplePaper
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            primaryButton(isReversed && !isTurning ? "次へ" : "裏返してみる") {
                if isReversed {
                    showingSetup = true
                } else {
                    isTurning = true
                }
            }
            .disabled(isTurning)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color(uiColor: .systemGroupedBackground))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: shakePulse)
        .sensoryFeedback(.impact(weight: .heavy), trigger: openingPulse)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: landPulse)
        .task(id: isTurning) {
            guard isTurning else { return }
            await turnSample()
        }
    }

    private var samplePaper: some View {
        Group {
            if isReversed {
                DiaryMarkupText(source: Self.sample, reversed: Self.reversedSample, mode: .comparison, reveal: true)
                    .accessibilityIdentifier("onboarding-comparison")
            } else {
                DiaryMarkupText(source: Self.sample)
            }
        }
        .diaryBodyTypography(.title3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
        .padding(24)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .id(isReversed)
        .transition(reduceMotion ? .opacity : .identity)
        .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : shakePulse) { paper, shake in
            paper.offset(x: shake * 2).rotationEffect(.degrees(shake * 0.8))
        } keyframes: { _ in
            KeyframeTrack(\.self) {
                LinearKeyframe(1, duration: 0.04)
                LinearKeyframe(-1, duration: 0.06)
                LinearKeyframe(0.8, duration: 0.06)
                LinearKeyframe(-0.6, duration: 0.06)
                LinearKeyframe(0.3, duration: 0.05)
                LinearKeyframe(0, duration: 0.05)
            }
        }
        .rotation3DEffect(.degrees(turnAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .shadow(color: .black.opacity(0.18 * sin(turnAngle * .pi / 180)), radius: 18, x: 0, y: 10)
        .scaleEffect(landScale)
        .overlay {
            OpeningBurst(trigger: openingPulse, size: 72, reduceMotion: reduceMotion)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func turnSample() async {
        do {
            shakePulse += 1
            try await Task.sleep(for: .milliseconds(320))
            openingPulse += 1
            try await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 560))
            if reduceMotion {
                withAnimation(.easeInOut(duration: 0.28)) { isReversed = true }
                try await Task.sleep(for: .milliseconds(280))
                landPulse += 1
            } else {
                let half = 0.24
                withAnimation(.easeIn(duration: half)) { turnAngle = 90 }
                try await Task.sleep(for: .seconds(half))
                isReversed = true
                withAnimation(.easeOut(duration: half)) { turnAngle = 0 }
                try await Task.sleep(for: .seconds(half))
                landPulse += 1
                withAnimation(.easeOut(duration: 0.08)) { landScale = 0.97 }
                try await Task.sleep(for: .milliseconds(80))
                withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) { landScale = 1 }
            }
            isTurning = false
        } catch {
            turnAngle = 0
            landScale = 1
            isTurning = false
        }
    }

    private var setupPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                explanation("Gemini で裏返す",
                            "Gemini が、その日の日記に合わせて言葉を選び、書き直します。裏返すときだけ、日記の本文を Google に送ります。写真は送りません。無料の APIキーでは、送った日記が Google のサービス改善に使われ、人が読むことがあります。")
                SecureField("Gemini APIキー", text: $apiKey)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .textFieldStyle(.roundedBorder)
                // キーの取り方が分からないと、初めての人はここで止まる。
                Link("APIキーを取る（Google AI Studio）", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    .font(.subheadline)
                    .underline()
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                primaryButton("同意して始める", action: finish)
                    .disabled(!hasKey)
                Button {
                    diaryService.replySource = .onDevice
                    complete()
                } label: {
                    Text("送らずに、この iPhone の中で裏返す").frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color(uiColor: .systemGroupedBackground))
        }
    }

    private func explanation(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.body)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .primaryButtonText()
        }
        .buttonStyle(.borderedProminent)
        .tint(.primary)
    }

    private func finish() {
        do {
            try diaryService.saveAPIKey(apiKey)
            diaryService.geminiConsent = true
            diaryService.replySource = .gemini
            Task { await diaryService.loadModels() }
            complete()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
