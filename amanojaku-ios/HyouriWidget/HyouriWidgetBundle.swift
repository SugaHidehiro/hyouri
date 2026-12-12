import SwiftUI
import WidgetKit

@main
struct HyouriWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TalkControl()
    }
}

private struct TalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "TalkControl") {
            ControlWidgetButton(action: TalkAboutTodayIntent()) {
                Label("今日のことを話す", systemImage: "mic.fill")
            }
        }
        .displayName("今日のことを話す")
    }
}
