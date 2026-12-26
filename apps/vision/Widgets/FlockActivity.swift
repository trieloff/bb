#if os(iOS)
    import ActivityKit
    import SwiftUI
    import WidgetKit

    /// All coordinators at work, on the Lock Screen and in the Dynamic Island.
    struct FlockActivity: Widget {
        var body: some WidgetConfiguration {
            ActivityConfiguration(for: FlockAttributes.self) { context in
                Text("\(context.state.waiting)").padding()
            } dynamicIsland: { context in
                DynamicIsland {
                    DynamicIslandExpandedRegion(.bottom) { Text("\(context.state.waiting)") }
                } compactLeading: {
                    Image(systemName: "tray.full.fill")
                } compactTrailing: {
                    Text("\(context.state.waiting)")
                } minimal: {
                    Text("\(context.state.waiting)")
                }
            }
        }
    }
#endif
