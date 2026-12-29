import SwiftUI

/// Small things only the person can do, to tick off as in Reminders. One that's
/// ticked stays for a moment, and a second tap takes the tick off again.
struct LooseEnds<Card: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let entries: [Attention.Entry]
    let part: InboxPage.Part
    let isDone: Bool
    let pile: PileStrip?
    @ViewBuilder let card: Card

    /// So few of them, and nothing else, that there's room for what comes.
    private var isNearlyEmpty: Bool {
        part == .all && focus.stops.count == 1 && entries.count <= 3 && places.inboxFirst == nil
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
            if part != .answers, !isNearlyEmpty { Section { card }.modifier(BareRow()).modifier(dimming) }
            if part != .card {
                Section {
                    ForEach(entries) { row($0) }
                } footer: {
                    if !focus.ticks.isEmpty { clear }
                }
                .modifier(dimming)
            }
            if isNearlyEmpty { UpNextView().padding(.top, 8).modifier(BareRow()) }
            if part == .all, places.isStacked || isNearlyEmpty { SnoozedLine(focus: focus).modifier(BareRow()) }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(InboxSize.gap)
        .contentMargins(.top, pile == nil ? 6 : 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: InboxSize.measure + 40)
        .animation(.unlessStill(), value: entries.map(\.id))
        .accessibilityIdentifier("loose-ends")
    }

    private var dimming: Dimming { Dimming(isDone: isDone) }

    private func isTicked(_ entry: Attention.Entry) -> Bool {
        focus.ticks.contains { $0.id == entry.id }
    }

    private func row(_ entry: Attention.Entry) -> some View {
        let isTicked = isTicked(entry)
        return Button {
            if isTicked {
                focus.untick(entry, on: model.board)
            } else {
                focus.tick(entry, on: model.board)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isTicked ? Shade.going : .softWords)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.text)
                        .strikethrough(isTicked)
                        .foregroundStyle(isTicked ? Shade.softWords : .words)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(entry.isWorkers ? "\(entry.name), \(entry.title)" : entry.name)
                        .font(.subheadline)
                        .foregroundStyle(Shade.softWords)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .frame(minHeight: InboxSize.target)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Rectangle().fill(Shade.paper))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isTicked ? "1" : "0")
        .accessibilityIdentifier("loose-end")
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
