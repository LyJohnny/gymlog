import GymCore
import SwiftUI
import WidgetKit

/// Placeholder bundle: owned by the widgets agent (This week, Last workout / Up next, lock screen, rest-timer Live Activity).
@main
struct GymLogWidgets: WidgetBundle {
    var body: some Widget {
        PlaceholderWidget()
    }
}

struct PlaceholderEntry: TimelineEntry {
    let date: Date
}

struct PlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlaceholderEntry { PlaceholderEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (PlaceholderEntry) -> Void) { completion(PlaceholderEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PlaceholderEntry>) -> Void) {
        completion(Timeline(entries: [PlaceholderEntry(date: .now)], policy: .never))
    }
}

struct PlaceholderWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymLogPlaceholder", provider: PlaceholderProvider()) { _ in
            Text("GymLog").containerBackground(Color(red: 0x1E / 255, green: 0x23 / 255, blue: 0x29 / 255), for: .widget)
        }
        .configurationDisplayName("GymLog")
        .supportedFamilies([.systemSmall])
    }
}
