import SwiftUI
import WidgetKit

/// The next thing that waits for the person, on the Home Screen.
struct OneCard: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OneCard", provider: OneCardTimeline()) { entry in
            Text(entry.waiting.map { "\($0)" } ?? "–").containerBackground(.fill, for: .widget)
        }
        .configurationDisplayName("Next up")
        .description("What waits for you.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct OneCardEntry: TimelineEntry {
    let date: Date
    var waiting: Int?
}

struct OneCardTimeline: TimelineProvider {
    func placeholder(in context: Context) -> OneCardEntry { OneCardEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (OneCardEntry) -> Void) {
        Task { completion(await read()) }
    }

    func getTimeline(
        in context: Context, completion: @escaping @Sendable (Timeline<OneCardEntry>) -> Void
    ) {
        Task { completion(Timeline(entries: [await read()], policy: .after(.now + 20 * 60))) }
    }

    private func read() async -> OneCardEntry {
        let attention = try? await ServerLink.current().attention()
        return OneCardEntry(date: .now, waiting: attention?.entries.count)
    }
}
