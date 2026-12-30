import SwiftUI
import WidgetKit

struct WristWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WristWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: WideCard(entry: entry)
            case .accessoryInline: OneLine(entry: entry)
            case .accessoryCorner: Corner(entry: entry)
            default: Round(entry: entry)
            }
        }
        .widgetURL(link)
    }

    private var link: URL? {
        entry.attention?.stops.first?.entries.first.map(AppLink.inbox) ?? AppLink.inbox
    }
}

extension WristWidgetEntry {
    /// All that waits: the same number as on the iPhone.
    fileprivate var count: Int { attention?.entries.count ?? 0 }

    fileprivate var symbol: String {
        guard let attention else { return "iphone" }
        guard let first = attention.stops.first else { return AttentionSymbol.calm }
        return first.kind.symbol
    }

    fileprivate var shade: Shade {
        guard let first = attention?.stops.first else { return attention == nil ? .softWords : .going }
        return first.kind.shade
    }

    fileprivate var spoken: String {
        guard let attention else { return Word.openApp }
        guard let first = attention.stops.first else { return Word.nothing }
        return "\(Word.waiting(count)). \(first.headline)"
    }

    /// "14:10", or "Yesterday".
    fileprivate var readWords: String? { readAt?.when(from: date) }
}

/// The week's water once around, and in the middle the sign and number of what waits.
private struct SignedRing: View {
    let entry: WristWidgetEntry
    /// Of the ring where it's widest.
    let width: Double
    /// In place of all colours.
    var only: Shade?

    var body: some View {
        ZStack {
            if entry.attention != nil, let water = entry.water {
                WaterRing(layers: water, width: width, only: only).widgetAccentable()
            }
            VStack(spacing: -1) {
                Image(systemName: entry.symbol)
                    .font(.system(size: entry.count > 0 ? 11 : 18, weight: .bold))
                    .signed(in: only ?? entry.shade)
                    .widgetAccentable()
                if entry.count > 0 {
                    Text("\(entry.count)").font(.system(size: 17, weight: .bold)).monospacedDigit()
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(width)
        }
        // What it says may have changed since.
        .opacity(entry.isOld ? 0.55 : 1)
    }
}

struct Round: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: WristWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            SignedRing(entry: entry, width: 9, only: mode == .fullColor ? nil : Shade(.white))
        }
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.spoken)
    }
}

struct Corner: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: WristWidgetEntry

    var body: some View {
        Image(systemName: entry.symbol)
            .font(.system(size: 20, weight: .semibold))
            .signed(in: mode == .fullColor ? entry.shade : Shade(.white))
            .widgetAccentable()
            .opacity(entry.isOld ? 0.55 : 1)
            .widgetLabel { Text(entry.count > 0 ? "\(entry.count)" : Word.app) }
            .containerBackground(.clear, for: .widget)
            .accessibilityLabel(entry.spoken)
    }
}

struct OneLine: View {
    let entry: WristWidgetEntry

    var body: some View {
        Label(entry.count > 0 ? "\(entry.count)" : Word.app, systemImage: entry.symbol)
            .accessibilityLabel(entry.spoken)
    }
}

/// The card, where there's room for one.
struct WideCard: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasGround
    let entry: WristWidgetEntry
    /// For pictures of it outside of a widget, where the system draws none.
    var drawsGround = false

    var body: some View {
        let stop = entry.attention?.stops.first
        let tone = (hasGround || drawsGround) && mode == .fullColor ? stop?.kind.tone ?? .plain : .plain
        HStack(spacing: 7) {
            SignedRing(
                entry: entry, width: 7.5,
                only: tone != .plain ? tone.words : mode == .fullColor ? nil : Shade(.white)
            )
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 0) {
                words(stop, tone)
                if entry.isOld, let time = entry.readWords {
                    Text(time).font(.system(size: 14)).foregroundStyle(tone.softWords)
                        .accessibilityLabel("Last heard \(time)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(tone.words)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if drawsGround { Rectangle().fill(tone.ground).padding(-10) } }
        .containerBackground(for: .widget) { Rectangle().fill(tone.ground) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.spoken)
    }

    @ViewBuilder
    private func words(_ stop: Attention.Stop?, _ tone: Tone) -> some View {
        if let stop {
            // "Harbor asks", or on a small watch only who.
            ViewThatFits(in: .horizontal) {
                // The face's own colours leave no room for a thread's.
                if case .one(let one) = stop, mode == .fullColor {
                    HStack(spacing: 5) {
                        LookTile(look: one.shown, side: 16)
                        heading(stop.headline)
                    }
                }
                heading(stop.headline)
                heading(stop.name)
            }
            Text(stop.fewWords).font(.system(size: 16)).lineLimit(1).minimumScaleFactor(0.85)
                .privacySensitive()
            if !entry.isOld, stop.kind != .loose {
                foot(stop.trailing, since: stop.stuckSince, tone) {
                    if let own = entry.own {
                        small(own, only: tone == .plain ? nil : tone.words)
                    }
                }
            }
        } else if let attention = entry.attention {
            heading("All done")
            ViewThatFits(in: .horizontal) {
                Text(attention.calm)
                // "5 at work", without what was merged.
                Text(attention.calm.prefix { $0 != "," })
            }
            .font(.system(size: 16))
            .lineLimit(1)
            .monospacedDigit()
            .foregroundStyle(tone.softWords)
            if !entry.isOld {
                foot(entry.readWords, tone) {
                    if let water = entry.water { small(water) }
                }
            }
        } else {
            heading(Word.app)
            Text(Word.openApp).font(.system(size: 16)).lineLimit(2)
        }
    }

    private func heading(_ words: String) -> some View {
        Text(words).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.85)
            .privacySensitive()
    }

    private func small(_ layers: WaterLayers, only: Shade? = nil) -> some View {
        LayeredWater(layers: layers, tint: .bright, tail: 3, only: only)
            .clipShape(.rect(cornerRadius: 3)).widgetAccentable()
    }

    /// The water, and beside it who waits, for how long, or from when it is.
    private func foot(
        _ words: String?, since start: Date? = nil, _ tone: Tone, @ViewBuilder water: () -> some View
    ) -> some View {
        HStack(spacing: 5) {
            water()
            if let start {
                HowLong(since: start, alignment: .trailing).font(.system(size: 13))
                    .foregroundStyle(tone.softWords)
            } else if let words {
                Text(words).font(.system(size: 13)).monospacedDigit().foregroundStyle(tone.softWords)
                    .fixedSize()
            }
        }
        .frame(height: 16)
        .padding(.top, 3)
    }
}

extension Attention.Stop {
    fileprivate var stuckSince: Date? {
        if case .one(let entry) = self, entry.kind == .stuck { entry.since } else { nil }
    }

    /// How many wait.
    fileprivate var trailing: String? {
        guard case .one(let entry) = self else { return nil }
        return entry.waiting > 0 ? (entry.waiting == 1 ? "1 waits" : "\(entry.waiting) wait") : nil
    }

    /// "Which teal?"
    fileprivate var fewWords: String {
        entries.first.map { $0.short ?? $0.text } ?? ""
    }
}
