#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit
    import SwiftUI
    import WidgetKit

    /// The card of the one that asks, and the week's water: on the Lock Screen, in the Dynamic Island, in the watch's Smart Stack
    /// and in CarPlay.
    struct FlockActivity: Widget {
        var body: some WidgetConfiguration {
            ActivityConfiguration(for: FlockAttributes.self) { context in
                FlockPlace(news: FlockNews(context.state, isStale: context.isStale))
            } dynamicIsland: { context in
                let news = FlockNews(context.state, isStale: context.isStale)
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        IslandSymbol(news: news).padding(.leading, IslandCard.margin)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        IslandWork(news: news).padding(.trailing, IslandCard.margin)
                    }
                    DynamicIslandExpandedRegion(.bottom) { IslandCard(news: news) }
                } compactLeading: {
                    IslandSign(news: news)
                } compactTrailing: {
                    IslandCount(news: news)
                } minimal: {
                    IslandMinimal(news: news)
                }
                // The water goes as far out as the system lets it.
                .contentMargins([.horizontal, .bottom], 0, for: .expanded)
                .widgetURL(news.link)
                .keylineTint(news.shade.dark)
            }
            .supplementalActivityFamilies([.small])
        }
    }
#endif
