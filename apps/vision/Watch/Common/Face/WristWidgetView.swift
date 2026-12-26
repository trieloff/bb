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
        return first.kind == .loose ? AttentionSymbol.queue : first.kind.symbol
    }

    fileprivate var shade: Shade {
        guard let first = attention?.stops.first else { return attention == nil ? .softWords : .going }
        return first.kind.shade
    }

    fileprivate var spoken: String {
        guard let attention else { return "Open bb on your iPhone" }
        guard let first = attention.stops.first else { return "Nothing for you" }
        return "\(count) for you. \(first.headline)"
    }

    /// "At 14:10", or "Yesterday".
    fileprivate var readWords: String? {
        guard let readAt else { return nil }
        let moment = readAt.moment(from: date)
        return Calendar.current.isDate(readAt, inSameDayAs: date) ? "At \(moment)" : moment
    }
}

/// Sign and number only.
struct Round: View {
    let entry: WristWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: entry.symbol)
                    .font(.system(size: entry.count > 0 ? 16 : 24, weight: .semibold))
                    .foregroundStyle(entry.shade)
                    .widgetAccentable()
                if entry.count > 0 {
                    Text("\(entry.count)").font(.system(size: 18, weight: .bold)).monospacedDigit()
                }
            }
            // What it says may have changed since.
            .opacity(entry.isOld ? 0.55 : 1)
        }
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.spoken)
    }
}

struct Corner: View {
    let entry: WristWidgetEntry

    var body: some View {
        Image(systemName: entry.symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(entry.shade)
            .widgetAccentable()
            .opacity(entry.isOld ? 0.55 : 1)
            .widgetLabel { Text(entry.count > 0 ? "\(entry.count)" : "bb") }
            .containerBackground(.clear, for: .widget)
            .accessibilityLabel(entry.spoken)
    }
}

struct OneLine: View {
    let entry: WristWidgetEntry

    var body: some View {
        Label(entry.count > 0 ? "\(entry.count)" : "bb", systemImage: entry.symbol)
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
        VStack(alignment: .leading, spacing: 0) {
            if let stop {
                TimelineView(.everyMinute) { now in
                    let trailing = entry.isOld ? entry.readWords : stop.trailing(at: now.date)
                    // "Harbor asks", or on a small watch only who.
                    ViewThatFits(in: .horizontal) {
                        heading(stop.headline, trailing, tone)
                        heading(stop.name, trailing, tone)
                        // At least when that was.
                        heading(stop.name, entry.isOld ? entry.readAt?.moment(from: entry.date) : nil, tone)
                    }
                }
                Text(stop.fewWords).font(.system(size: 16)).lineLimit(1).privacySensitive()
                Spacer(minLength: 0)
                if let pace = entry.pace, pace.hasLine {
                    PaceLine(pace: pace, tone: tone, width: 2, mark: 13, fill: 0.4, saysTime: false)
                        .frame(height: 22)
                }
            } else if let attention = entry.attention {
                heading("Nothing for you", nil, tone)
                ViewThatFits(in: .horizontal) {
                    calm(attention.calm)
                    // "5 at work", without what was merged.
                    calm(attention.calm.prefix { $0 != "," })
                    calm("")
                }
                .foregroundStyle(tone.softWords)
                Spacer(minLength: 0)
                Flock(paces: entry.paces, strength: 0.5, width: 0.9).frame(height: 22)
            } else {
                heading("bb", nil, tone)
                Text("Open bb on your iPhone").font(.system(size: 16)).lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(tone.words)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { if drawsGround { Rectangle().fill(tone.ground).padding(-10) } }
        .containerBackground(for: .widget) { Rectangle().fill(tone.ground) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.spoken)
    }

    /// How it goes, and when that was.
    private func calm(_ words: some StringProtocol) -> some View {
        HStack(spacing: 4) {
            if !words.isEmpty {
                Text(words)
                Spacer(minLength: 4)
            }
            entry.readWords.map { Text($0) }
        }
        .font(.system(size: 16))
        .lineLimit(1)
        .monospacedDigit()
    }

    private func heading(_ words: String, _ trailing: String?, _ tone: Tone) -> some View {
        HStack(spacing: 5) {
            Image(systemName: entry.symbol)
                .foregroundStyle(tone == .plain ? entry.shade : tone.words)
                .widgetAccentable()
            Text(words).fontWeight(.bold).minimumScaleFactor(0.85).privacySensitive()
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing).font(.system(size: 15)).foregroundStyle(tone.softWords)
                    .fixedSize()
            }
        }
        .font(.system(size: 16))
        .lineLimit(1)
        .monospacedDigit()
    }
}

extension Attention.Stop {
    /// Who waits, or for how long, if that's known.
    fileprivate func trailing(at now: Date) -> String? {
        guard case .one(let entry) = self else { return nil }
        if entry.kind == .stuck { return entry.since.span(until: now) }
        return entry.waiting > 0 ? (entry.waiting == 1 ? "1 waits" : "\(entry.waiting) wait") : nil
    }

    /// "Which teal?"
    fileprivate var fewWords: String {
        if case .one(let entry) = self { entry.short ?? entry.text } else { title }
    }
}
