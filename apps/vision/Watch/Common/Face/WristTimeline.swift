import SwiftUI
import WidgetKit

/// What the face shows at one time.
struct WristWidgetEntry: TimelineEntry {
    let date: Date
    /// Nil if there's no news at all.
    var attention: Attention?
    /// Of all, and of who asks first.
    var water: WaterLayers?
    var own: WaterLayers?
    var readAt: Date?
    /// Whether the last news is too old to trust.
    var isOld = false

    /// Brings it up in the Smart Stack while something waits.
    var relevance: TimelineEntryRelevance? {
        guard !isOld, let first = attention?.stops.first else { return .init(score: 0) }
        return .init(score: first.kind.tone == .red ? 100 : first.kind == .loose ? 10 : 50)
    }
}

struct WristTimeline: TimelineProvider {
    /// The system gives a widget 40 to 70 of these a day.
    private static let pause: TimeInterval = 30 * 60
    /// The app has just asked itself, and has the widget draw it.
    private static let fresh: TimeInterval = 60
    private static let old: TimeInterval = 60 * 60

    func placeholder(in context: Context) -> WristWidgetEntry { WristWidgetEntry(date: .now) }

    func getSnapshot(
        in context: Context, completion: @escaping @Sendable (WristWidgetEntry) -> Void
    ) {
        completion(Self.entries(Kept.shared, at: .now)[0])
    }

    func getTimeline(
        in context: Context, completion: @escaping @Sendable (Timeline<WristWidgetEntry>) -> Void
    ) {
        Task {
            await Self.read(into: .shared)
            completion(
                Timeline(
                    entries: Self.entries(.shared, at: .now), policy: .after(.now + Self.pause)))
        }
    }

    private static func read(into kept: Kept) async {
        let age = kept.read(.queue).map { -$0.time.timeIntervalSinceNow } ?? .infinity
        guard age > fresh, let link = try? ServerLink.current() else { return }
        if let data = try? await link.call("listQueue", [String: String]()),
            (try? PluginAnswer.result(Attention.self, data)) != nil
        {
            kept.write(data, as: .queue)
        }
        let linesAge = kept.read(.coordinators).map { -$0.time.timeIntervalSinceNow } ?? .infinity
        if linesAge > 6 * 60 * 60,
            let data = try? await link.call("listCoordinators", [String: String]()),
            (try? ServerLink.coordinators(in: data)) != nil
        {
            kept.write(data, as: .coordinators)
        }
        let workAge = kept.read(.work).map { -$0.time.timeIntervalSinceNow } ?? .infinity
        if workAge > 60 * 60, let data = try? await link.call("listWork", [String: String]()),
            (try? ServerLink.water(in: data)) != nil
        {
            kept.write(data, as: .work)
        }
    }

    /// What was read last, now and once it's old.
    static func entries(_ kept: Kept, at now: Date) -> [WristWidgetEntry] {
        guard let attention = kept.attention, let time = kept.read(.queue)?.time else {
            return [WristWidgetEntry(date: now)]
        }
        let water = kept.water
        let first = WristWidgetEntry(
            date: now, attention: attention, water: water.flatMap { WaterLayers($0, at: now) },
            own: attention.stops.first?.ownerID.flatMap { id in
                water.flatMap { WaterLayers($0, of: id, at: now) }
            }, readAt: time, isOld: now.timeIntervalSince(time) >= old)
        guard !first.isOld else { return [first] }
        return [
            first,
            WristWidgetEntry(
                date: time + old, attention: attention, water: first.water, own: first.own,
                readAt: time, isOld: true),
        ]
    }
}
