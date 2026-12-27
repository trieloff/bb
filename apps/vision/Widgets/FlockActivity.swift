#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit
    import SwiftUI
    import WidgetKit

    /// All coordinators as one flock of lines, and in it the card of the one that
    /// asks: on the Lock Screen, in the Dynamic Island, in the watch's Smart Stack
    /// and in CarPlay.
    struct FlockActivity: Widget {
        var body: some WidgetConfiguration {
            ActivityConfiguration(for: FlockAttributes.self) { context in
                FlockPlace(news: FlockNews(context.state, isStale: context.isStale))
            } dynamicIsland: { context in
                let news = FlockNews(context.state, isStale: context.isStale)
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) { IslandSymbol(news: news) }
                    DynamicIslandExpandedRegion(.trailing) { IslandWork(news: news) }
                    DynamicIslandExpandedRegion(.bottom) { IslandCard(news: news) }
                } compactLeading: {
                    IslandSign(news: news)
                } compactTrailing: {
                    IslandCount(news: news)
                } minimal: {
                    IslandMinimal(news: news)
                }
                .widgetURL(news.link)
                .keylineTint(news.shade.dark)
            }
            .supplementalActivityFamilies([.small])
        }
    }
#endif
