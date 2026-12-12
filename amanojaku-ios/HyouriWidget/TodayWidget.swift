import AmanojakuCore
import SwiftUI
import WidgetKit

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: TodayTimeline()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("今日のことを話す")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

private struct TodayEntry: TimelineEntry {
    let date: Date
    let state: TodayWidgetState

    var url: URL {
        switch state {
        case .talk: URL(string: "hyouri://talk")!
        case .waiting: URL(string: "hyouri://home")!
        case .delivered: URL(string: "hyouri://open")!
        }
    }
}

private struct TodayTimeline: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, state: .talk)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries(from: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        completion(Timeline(entries: entries(from: .now), policy: .never))
    }

    private func entries(from now: Date) -> [TodayEntry] {
        let state = TodayWidgetState.sharedDefaults?.data(forKey: TodayWidgetState.defaultsKey).flatMap {
            try? JSONDecoder().decode(TodayWidgetState.self, from: $0)
        } ?? .talk
        guard case let .waiting(delivery, diaryID, replyReady) = state else {
            return [TodayEntry(date: now, state: state)]
        }
        let delivered = TodayWidgetState.delivered(delivery: delivery, diaryID: diaryID)
        if replyReady, delivery <= now { return [TodayEntry(date: now, state: delivered)] }

        var entries = [TodayEntry(date: now, state: state)]
        let calendar = Calendar.current
        let deliveryDay = calendar.startOfDay(for: delivery)
        // 日付をまたいだら「明日」「今日」の表記を更新する。
        if let dayBefore = calendar.date(byAdding: .day, value: -1, to: deliveryDay), dayBefore > now {
            entries.append(TodayEntry(date: dayBefore, state: state))
        }
        if deliveryDay > now, deliveryDay < delivery || !replyReady {
            entries.append(TodayEntry(date: deliveryDay, state: state))
        }
        if replyReady { entries.append(TodayEntry(date: delivery, state: delivered)) }
        return entries
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: TodayEntry

    private var isCircular: Bool { family == .accessoryCircular }

    var body: some View {
        VStack(alignment: isCircular ? .center : .leading, spacing: isCircular ? 2 : 5) {
            switch entry.state {
            case .talk:
                Image(systemName: "mic.fill")
                    .font(family == .systemSmall ? .title2 : .body)
                    .accessibilityHidden(true)
                Text("今日のことを話す")
            case let .waiting(delivery, _, _):
                Text("\(deliveryDay(delivery)) \(clock(delivery)) に届きます")
                // アプリの「あと 32時間18分」とそろえる。秒は刻まない。
                Text("あと \(Text(delivery, style: .relative))")
                    .font(timeFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            case .delivered:
                Circle()
                    .fill(DiaryDesign.vermillion)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text("裏返った日記が届きました")
            }
        }
        .font(isCircular ? .system(size: 10, weight: .medium) : .headline)
        .multilineTextAlignment(isCircular ? .center : .leading)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCircular ? .center : .leading)
        .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
        .accessibilityElement(children: .combine)
        .widgetURL(entry.url)
    }

    private var timeFont: Font {
        DiaryDesign.displayFont(isCircular ? .footnote : .subheadline, typeSize: typeSize)
    }

    private func deliveryDay(_ delivery: Date) -> Text {
        let calendar = Calendar.current
        if calendar.isDate(delivery, inSameDayAs: entry.date) { return Text("今日") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: entry.date),
           calendar.isDate(delivery, inSameDayAs: tomorrow) { return Text("明日") }
        return Text(delivery.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP"))))
            .font(timeFont)
    }

    private func clock(_ delivery: Date) -> Text {
        let time = Calendar.current.dateComponents([.hour, .minute], from: delivery)
        return Text(String(format: "%d:%02d", time.hour ?? 0, time.minute ?? 0)).font(timeFont)
    }
}
