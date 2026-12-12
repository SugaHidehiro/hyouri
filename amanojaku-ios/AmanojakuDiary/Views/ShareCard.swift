import AmanojakuCore
import CoreTransferable
import CoreText
import SwiftUI
import UniformTypeIdentifiers

struct ShareCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0
    @State private var preparedCard: PreparedCard?
    @State private var renderingFailed = false

    private let excerpts: [ShareExcerpt]

    init(source: String, reversed: String) {
        excerpts = ShareExcerpt.candidates(source: source, reversed: reversed)
    }

    var body: some View {
        NavigationStack {
            Group {
                if excerpts.isEmpty {
                    ContentUnavailableView("送れる一文がありません", systemImage: "photo")
                } else {
                    cardPreviews
                        .safeAreaInset(edge: .bottom) {
                            shareButton
                                .buttonStyle(.borderedProminent)
                                .tint(.primary)
                                .padding(.horizontal)
                                .padding(.vertical, 12)
                                .background(.bar)
                        }
                }
            }
            .navigationTitle("一文を送る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .task(id: selection) { prepareSelectedCard() }
        .alert("画像を作成できませんでした", isPresented: $renderingFailed) {
            Button("閉じる", role: .cancel) {}
        }
    }

    private var cardPreviews: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = width * 5 / 4
            ScrollView {
                if excerpts.count == 1 {
                    ShareCard(excerpt: excerpts[0], width: width)
                } else {
                    TabView(selection: $selection) {
                        ForEach(excerpts.indices, id: \.self) { index in
                            ShareCard(excerpt: excerpts[index], width: width)
                                .frame(height: height + 36, alignment: .top)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                    .frame(height: height + 36)
                }
            }
        }
    }

    @ViewBuilder
    private var shareButton: some View {
        if let preparedCard, preparedCard.index == selection {
            ShareLink(
                item: preparedCard.png,
                preview: SharePreview("hyouri", image: Image(uiImage: preparedCard.image))
            ) {
                shareLabel
            }
        } else {
            Button {} label: { shareLabel }
                .disabled(true)
        }
    }

    private var shareLabel: some View {
        Text("画像を送る")
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .primaryButtonText()
    }

    private func prepareSelectedCard() {
        guard excerpts.indices.contains(selection) else { return }
        let renderer = ImageRenderer(content: ShareCard(excerpt: excerpts[selection], width: 1080))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.pngData() else {
            renderingFailed = true
            return
        }
        preparedCard = PreparedCard(index: selection, image: image, png: PNG(data: data))
    }

    private struct PreparedCard {
        let index: Int
        let image: UIImage
        let png: PNG
    }

    private struct PNG: Transferable {
        let data: Data

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .png) { $0.data }
        }
    }
}

private struct ShareCard: View {
    let excerpt: ShareExcerpt
    let width: CGFloat

    private let paper = Color(red: 251 / 255, green: 248 / 255, blue: 242 / 255)
    private let ink = Color(red: 26 / 255, green: 26 / 255, blue: 26 / 255)
    private let vermillion = Color(red: 204 / 255, green: 34 / 255, blue: 20 / 255)

    var body: some View {
        let scale = width / 1080
        let count = CGFloat(excerpt.original.count + excerpt.separator.count + excerpt.addition.count)
        let size = (64 - 24 * min(1, max(0, (count - 36) / 84))) * scale
        let font = DiaryDesign.bodyFont(.body, typeSize: .large).withSize(size)
        let original = Text(excerpt.original + excerpt.separator).foregroundStyle(ink.opacity(0.72))
        let addition = Text(excerpt.addition).foregroundStyle(ink).customAttribute(DiffAdded())
        Text("\(original)\(addition)")
            .font(Font(font as CTFont))
            .lineSpacing(size * 0.8)
            .multilineTextAlignment(.leading)
            .textRenderer(DiffRevealRenderer(progress: 1, highlight: vermillion.opacity(0.15), strike: ink))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 96 * scale)
            .offset(y: -60 * scale)
            .frame(width: width, height: width * 5 / 4)
            .background(paper)
            .overlay(alignment: .bottomLeading) {
                Image("Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 44 * scale)
                    .padding(.leading, 96 * scale)
                    .padding(.bottom, 76 * scale)
            }
            .environment(\.colorScheme, .light)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(excerpt.original + excerpt.separator + excerpt.addition)
    }
}
