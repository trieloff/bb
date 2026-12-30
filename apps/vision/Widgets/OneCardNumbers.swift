import SwiftUI

/// The numbers beside a card. One that isn't known isn't there.
enum OneCardNumber: CaseIterable, Sendable {
    case forYou, failing, active, unread, issues, passing, red, draft, merged

    static let few: [Self] = [.forYou, .failing, .active, .unread, .passing, .red]
    static let rows: [[Self]] = [[.forYou, .failing, .active, .unread, .issues], [.passing, .red, .draft, .merged]]
    static let ofThreads: [Self] = [.active, .unread]

    func spoken(_ count: Int) -> String {
        let pulls = count == 1 ? "pull request" : "pull requests"
        return switch self {
        case .forYou: "\(count) for you"
        case .failing: "\(count) failing"
        case .active: "\(count) at work"
        case .unread: "\(count) unread"
        case .issues: count == 1 ? "1 open issue" : "\(count) open issues"
        case .passing: "\(count) \(pulls) with checks passed"
        case .red: "\(count) \(pulls) with checks failed"
        case .draft: "\(count) draft \(pulls)"
        case .merged: "\(count) \(pulls) merged in a day"
        }
    }

    /// Where what it counts is.
    var link: URL {
        switch self {
        case .forYou, .failing: AppLink.inbox
        case .active, .unread: AppLink.work
        case .issues, .passing, .red, .draft, .merged: AppLink.projects
        }
    }
}

/// What a widget has beside its card.
struct OneCardDesk: Equatable, Sendable {
    var numbers: [OneCardNumber: Int] = [:]
    var next: OneCardNext?
    /// How many drafts have failing checks, and so are in both numbers.
    var draftFailing: Int?
    /// The week's, where it shows.
    var water: WaterLayers?
    /// From when it all is, if the server didn't answer since.
    var asOf: Date?
}

extension OneCardDesk {
    /// Of all coordinators, or of the `one` that the widget is for.
    init(
        _ attention: Attention, stops: [Attention.Stop], next: OneCardNext?, isForOne: Bool,
        one: ServerLink.Coordinator?
    ) {
        self.next = next
        draftFailing = isForOne ? one?.numbers?.prDraftFailing : attention.pulls?.draftFailing
        let pulls = isForOne ? one?.numbers.map { ($0.prPassing, $0.prFailing, $0.prDraft) }
            : attention.pulls.map { ($0.passing, $0.failing, $0.draft) }
        let known: [OneCardNumber: Int?] = [
            // As the app's badge has it, where the small things are one.
            .forYou: stops.count,
            .failing: stops.flatMap(\.entries).count { [.stuck, .failed].contains($0.kind) },
            .active: next?.active, .unread: next?.unread,
            .issues: isForOne ? one?.numbers?.issuesOpen : attention.issues,
            .passing: pulls?.0, .red: pulls?.1, .draft: pulls?.2,
            .merged: isForOne ? one?.numbers?.prMergedLastDay : attention.mergedLastDay,
        ]
        numbers = known.compactMapValues(\.self)
    }
}

/// Some of the numbers in columns of the same width, in the same place whether others are
/// known or not.
struct NumberRow: View {
    let kinds: [OneCardNumber]
    let numbers: [OneCardNumber: Int]
    /// How many columns there are, if other rows have more.
    var columns: Int?
    let tone: Tone
    var font = Font.callout

    var body: some View {
        HStack(spacing: 0) {
            ForEach(kinds, id: \.self) { kind in
                Group {
                    if let count = numbers[kind] {
                        Link(destination: kind.link) { NumberMark(kind: kind, count: count, tone: tone) }
                            .accessibilityLabel(kind.spoken(count))
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(kinds.count..<max(kinds.count, columns ?? 0), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity).frame(height: 1)
            }
        }
        .font(font.weight(.medium))
    }
}

/// A sign with its number.
struct NumberMark: View {
    let kind: OneCardNumber
    let count: Int
    let tone: Tone

    var body: some View {
        HStack(spacing: 4) {
            NumberSign(kind: kind, tone: tone, isQuiet: count == 0)
            Text(count, format: .number).monospacedDigit()
                .foregroundStyle(words).fixedSize(horizontal: false, vertical: true)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var words: Shade {
        // Where there's none, nothing should catch the eye.
        if count == 0 { return tone.softWords }
        return kind == .failing && tone != .tinted ? .alarming : tone.words
    }
}

struct NumberSign: View {
    let kind: OneCardNumber
    let tone: Tone
    /// Whether there's nothing to count.
    var isQuiet = false

    @ScaledMetric(relativeTo: .callout) private var size = 17

    var body: some View {
        sign.fontWeight(.semibold).frame(minWidth: size, minHeight: size).widgetAccentable().opacity(isQuiet ? 0.7 : 1)
    }

    private func shade(_ shade: Shade) -> Shade {
        isQuiet ? tone.softWords : tone == .tinted ? tone.words : shade
    }

    @ViewBuilder private var sign: some View {
        switch kind {
        case .forYou:
            if tone == .tinted || isQuiet {
                Image(systemName: "checklist").foregroundStyle(shade(.words))
            } else {
                Image(systemName: "checklist").font(.system(size: size * 0.55))
                    .foregroundStyle(Tone.orange.words)
                    .frame(width: size + 1, height: size + 1)
                    .background(Tone.orange.ground, in: .circle)
            }
        case .failing: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(shade(.alarming))
        case .active: Image(systemName: "gearshape.fill").foregroundStyle(shade(.softWords))
        case .unread: Circle().fill(shade(.news)).frame(width: size * 0.62, height: size * 0.62)
        case .issues: gitHub(.issue)
        case .draft: gitHub(.pullDraft)
        case .merged: gitHub(.pullMerged)
        case .passing: checked("checkmark.circle.fill", .pullOpen)
        case .red: checked("xmark.circle.fill", .alarming)
        }
    }

    private func gitHub(_ sign: GitHubSign) -> some View {
        Image(sign: sign.symbol).foregroundStyle(shade(sign.shade))
    }

    /// How the checks went, at the corner of an open pull request, which makes room for it.
    private func checked(_ symbol: String, _ shade: Shade) -> some View {
        let badge = size * 0.6
        return gitHub(.pull)
            .padding(.trailing, badge * 0.7)
            .overlay(alignment: .bottomTrailing) {
                Circle().frame(width: badge + 2, height: badge + 2)
                    .offset(x: 1, y: badge * 0.3 + 1)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: symbol).font(.system(size: badge, weight: .bold))
                    .foregroundStyle(self.shade(shade))
                    .frame(width: badge, height: badge)
                    .offset(y: badge * 0.3)
            }
    }
}
