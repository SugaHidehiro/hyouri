import SwiftUI

struct BouncyMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat

    private struct Pose {
        var width = 1.0
        var height = 1.0
        var lift = 0.0
        var angle = 0.0
    }

    var body: some View {
        Group {
            if reduceMotion {
                Self.glyph(size: size).keyframeAnimator(initialValue: 1.0, repeating: true) { mark, opacity in
                    mark.opacity(opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.self) {
                        CubicKeyframe(0.62, duration: 1.2)
                        CubicKeyframe(1, duration: 1.2)
                    }
                }
            } else {
                Self.glyph(size: size).keyframeAnimator(initialValue: Pose(), repeating: true) { mark, pose in
                    mark
                        .scaleEffect(x: pose.width, y: pose.height, anchor: .bottom)
                        .rotationEffect(.degrees(pose.angle))
                        .offset(y: pose.lift)
                } keyframes: { _ in
                    KeyframeTrack(\.width) {
                        CubicKeyframe(1.15, duration: 0.20)
                        CubicKeyframe(0.90, duration: 0.26)
                        CubicKeyframe(1.06, duration: 0.30)
                        SpringKeyframe(1, duration: 0.64, spring: .smooth)
                    }
                    KeyframeTrack(\.height) {
                        CubicKeyframe(0.80, duration: 0.20)
                        CubicKeyframe(1.15, duration: 0.26)
                        CubicKeyframe(0.92, duration: 0.30)
                        SpringKeyframe(1, duration: 0.64, spring: .smooth)
                    }
                    KeyframeTrack(\.lift) {
                        LinearKeyframe(0, duration: 0.20)
                        CubicKeyframe(-10, duration: 0.26)
                        CubicKeyframe(0, duration: 0.30)
                        LinearKeyframe(0, duration: 0.64)
                    }
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(-12, duration: 0.20)
                        CubicKeyframe(12, duration: 0.36)
                        SpringKeyframe(0, duration: 0.84, spring: .bouncy)
                    }
                }
            }
        }
        .foregroundStyle(DiaryDesign.vermillion)
        .accessibilityHidden(true)
    }

    fileprivate nonisolated static func glyph(size: CGFloat) -> some View {
        Text("!")
            .font(.system(size: size, weight: .black, design: .rounded))
    }
}

struct GeneratingStatus: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 2))
        layout {
            BouncyMark(size: 44)
            Text("裏返しています…")
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("diary-generating")
        }
    }
}

struct DeliveryHero: View {
    let date: Date?
    var opening = false
    var openingPulse = 0
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let markSize: CGFloat = 72

    var body: some View {
        VStack(spacing: 12) {
            BouncyMark(size: markSize)
                .frame(height: 88)
                .opacity(opening ? 0 : 1)
                .overlay {
                    OpeningBurst(trigger: openingPulse, size: markSize, reduceMotion: reduceMotion)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .zIndex(1)
            Text("裏返った日記が届きました")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("diary-delivered")
            if let date {
                Text("\(date.formatted(.dateTime.month().day()))の日記")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(action: open) {
                Text("開く")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .primaryButtonText()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            // 朱は「！」と未読と書き足しの下地だけに使い、押すボタンはほかと同じ黒にする（2026-12-12）。
            .tint(.primary)
            .disabled(opening)
            .opacity(opening ? 0 : 1)
            .accessibilityHidden(opening)
        }
        .frame(maxWidth: .infinity)
    }
}

struct OpeningBurst: View {
    let trigger: Int
    let size: CGFloat
    let reduceMotion: Bool

    private struct Frame {
        var scale = 1.0
        var opacity = 0.0
        var spread = 0.0
        var rayOpacity = 0.0
    }

    var body: some View {
        Color.clear
            .frame(width: 136, height: 136)
            .keyframeAnimator(initialValue: Frame(), trigger: trigger) { _, frame in
                ZStack {
                    if !reduceMotion {
                        ForEach(0..<8) { index in
                            Capsule()
                                .frame(width: 4, height: 14)
                                .offset(y: -30 - 38 * frame.spread)
                                .rotationEffect(.degrees(Double(index) * 45))
                        }
                        .opacity(frame.rayOpacity)
                    }
                    BouncyMark.glyph(size: size)
                        .scaleEffect(reduceMotion ? 1 : frame.scale)
                        .opacity(frame.opacity)
                }
                .frame(width: 136, height: 136)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(1.65, duration: 0.20, spring: .bouncy)
                    SpringKeyframe(1.35, duration: 0.35, spring: .smooth)
                    MoveKeyframe(1)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(1)
                    LinearKeyframe(1, duration: reduceMotion ? 0.10 : 0.30)
                    LinearKeyframe(0, duration: reduceMotion ? 0.20 : 0.25)
                }
                KeyframeTrack(\.spread) {
                    CubicKeyframe(1, duration: 0.55)
                    MoveKeyframe(0)
                }
                KeyframeTrack(\.rayOpacity) {
                    LinearKeyframe(1, duration: 0.08)
                    LinearKeyframe(0, duration: 0.47)
                }
            }
            .foregroundStyle(DiaryDesign.vermillion)
    }
}

/// 黒地（ダークでは白地）の主ボタンの文字。tint を primary にすると、ダークで白地に白い文字になるため。
private struct PrimaryButtonText: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.foregroundStyle(isEnabled ? Color(uiColor: .systemBackground) : .secondary)
    }
}

extension View {
    func primaryButtonText() -> some View { modifier(PrimaryButtonText()) }
}
