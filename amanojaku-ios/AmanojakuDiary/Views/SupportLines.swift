import SwiftUI

struct SupportLines: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("いま、話せる相手がいます")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("どちらも24時間・無料")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            phoneLink("#いのちSOS　0120-061-338", number: "0120061338")
            phoneLink("よりそいホットライン　0120-279-338", number: "0120279338")
            Link(destination: URL(string: "https://www.mhlw.go.jp/mamorouyokokoro/")!) {
                Text("ほかの相談先")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .tint(.primary)
    }

    private func phoneLink(_ title: String, number: String) -> some View {
        Link(destination: URL(string: "tel:\(number)")!) {
            Label(title, systemImage: "phone")
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
    }
}
