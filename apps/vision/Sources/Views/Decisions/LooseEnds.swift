import SwiftUI

/// Small things only the person can do, to tick off as in Reminders. One that's
/// ticked stays for a moment, and a second tap takes the tick off again. The line below
/// it opens its thread.
struct LooseEnds<Card: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let entries: [Attention.Entry]
    let part: InboxPage.Part
    let isDone: Bool
    let pile: PileStrip?
    @ViewBuilder let card: Card
    @State private var width = 0.0

    /// So few of them, and nothing else, that there's room for what comes.
    private var isNearlyEmpty: Bool {
        part == .all && focus.stops.count == 1 && entries.count <= 3 && places.inboxFirst == nil
    }

    /// Beside the column that the Inbox's other cards have too; nil where there's no room for
    /// more than that. The list itself is as wide as the screen, and its scroll bar at the edge.
    private var margin: CGFloat? {
        width > InboxSize.measure ? (width - InboxSize.measure) / 2 + 16 : nil
    }

    var body: some View {
        List {
            if let pile, !isNearlyEmpty {
                Section { pile }
                    // It goes from one edge to the other.
                    .listSectionMargins([.top, .horizontal], 0)
                    .listSectionSpacing(6)
                    .modifier(BareRow())
            }
            Group {
                if part != .answers, !isNearlyEmpty {
                    Section { card.modifier(arriving) }.modifier(BareRow()).modifier(dimming)
                }
                if part != .card {
                    Section {
                        ForEach(entries) { row($0).modifier(arriving) }
                    } footer: {
                        if !focus.ticks.isEmpty { clear }
                    }
                    .modifier(dimming)
                }
                Section {
                    if isNearlyEmpty { UpNextView().padding(.top, 8) }
                    if part == .all, places.isStacked || isNearlyEmpty { SnoozedLine(focus: focus) }
                }
                .modifier(BareRow())
            }
            .listSectionMargins(.horizontal, margin)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(InboxSize.gap)
        .contentMargins(.top, pile == nil ? 6 : 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .animation(.unlessStill(), value: entries.map(\.id))
        .accessibilityIdentifier("loose-ends")
    }

    private var dimming: Dimming { Dimming(isDone: isDone) }
    /// Without the pile, which was there before.
    private var arriving: Arrives { Arrives(places.isStacked ? focus.arrival : nil) }

    private func isTicked(_ entry: Attention.Entry) -> Bool {
        focus.ticks.contains { $0.id == entry.id }
    }

    private func row(_ entry: Attention.Entry) -> some View {
        let isTicked = isTicked(entry)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { toggle(entry) } label: {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isTicked ? Shade.going : .softWords)
                    .contentTransition(.symbolEffect(.replace))
                    .padding(10)
                    .contentShape(.rect)
            }
            .padding(-10)
            // The words beside it do the same.
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Button { toggle(entry) } label: {
                    Text(entry.text)
                        .strikethrough(isTicked)
                        .foregroundStyle(isTicked ? Shade.softWords : .words)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .accessibilityAddTraits(.isToggle)
                .accessibilityValue(isTicked ? "1" : "0")
                .accessibilityIdentifier("loose-end")
                threadLine(entry)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .frame(minHeight: InboxSize.target)
        .contentShape(.rect)
        .listRowBackground(Rectangle().fill(Shade.paper))
        .sensoryFeedback(.success, trigger: isTicked) { !$0 && $1 }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !isTicked { ways(entry) }
        }
        .contextMenu {
            if isTicked {
                Button("Open thread", systemImage: "arrow.up.right") { open(entry) }
            } else {
                EntryActions(focus: focus, entry: entry, open: open)
            }
        }
    }

    private func toggle(_ entry: Attention.Entry) {
        if isTicked(entry) {
            focus.untick(entry, on: model.board)
        } else {
            focus.tick(entry, on: model.board)
        }
    }

    /// Where it comes from, which leads there.
    private func threadLine(_ entry: Attention.Entry) -> some View {
        Button { open(entry) } label: {
            Text(entry.isWorkers ? "\(entry.name), \(entry.title)" : entry.name)
                .font(.subheadline)
                .foregroundStyle(Shade.softWords)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Easier to hit than the line is high, without moving anything.
                .padding(.top, 2)
                .padding(.bottom, 14)
                .contentShape(.rect)
        }
        .padding(.top, -2)
        .padding(.bottom, -14)
        .accessibilityHint("Opens the thread")
        .accessibilityIdentifier("loose-end-thread")
    }

    @ViewBuilder
    private func ways(_ entry: Attention.Entry) -> some View {
        Button("Hand back", systemImage: "arrow.uturn.backward") {
            focus.give(
                entry.act(.handBack), to: entry, saying: "Back to \(entry.name)", on: model.board)
        }
        .tint(.orange)
        if model.board.desk.canPutOff {
            Button("Tomorrow", systemImage: "sun.max") {
                focus.putOff(entry, until: QuickSnooze.morning(in: 1, from: .now), on: model.board)
            }
            .tint(.indigo)
        }
    }

    private func open(_ entry: Attention.Entry) {
        guard let server = model.activeProfileID else { return }
        places.open(
            ThreadReference(
                profileID: server, threadID: entry.threadID, projectID: entry.projectID))
    }

    private var clear: some View {
        Button("Clear") { focus.clearTicks() }
            .buttonStyle(
                RoomyButtonStyle(
                    width: InboxSize.target, height: InboxSize.target, alignment: .trailing)
            )
            .font(.subheadline.bold())
            .foregroundStyle(Shade.link)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityHint("Takes what's ticked off out of view")
    }
}

/// Something in the list that's no row of it.
private struct BareRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

private struct Dimming: ViewModifier {
    let isDone: Bool

    func body(content: Content) -> some View {
        content.disabled(isDone).opacity(isDone ? 0.45 : 1)
    }
}
