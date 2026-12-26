import SwiftUI
import WidgetKit

@main
struct WatchWidgets: WidgetBundle {
    var body: some Widget { WristWidget() }
}

/// The card that's first, on the watch's face and in its Smart Stack.
struct WristWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WristCard", provider: WristTimeline()) { entry in
            WristWidgetView(entry: entry)
        }
        .configurationDisplayName("Next up")
        .description("What waits for you.")
        .supportedFamilies([
            .accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner,
        ])
    }
}
