import SwiftUI

/// Small things only the person can do, to tick off as in Reminders. One that's
/// ticked stays for a moment, and a second tap takes the tick off again. The line below
/// it opens its thread.
struct LooseEnds<Card: View>: View {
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

    /// The pile has its name already, or the list beside it.
    private var hasCard: Bool {
        part == .card || part == .all && !isNearlyEmpty && pile == nil && !places.showsList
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
                if hasCard {
                    Section { card.modifier(arriving) }.modifier(BareRow()).modifier(dimming)
                }
                if part != .card {
                    Section {
                        ForEach(entries) { entry in
                            LooseEndRow(focus: focus, entry: entry).modifier(arriving)
                                .edge(ofThread: entry.paceID, named: entry.name, inList: true)
                        }
                    } footer: {
                        if entries.contains(where: focus.isTicked) { clear }
                    }
                    .modifier(dimming)
                    if !focus.elsewhere.isEmpty {
                        Section { ElsewhereFold(focus: focus) }.modifier(BareRow())
                        if focus.showsElsewhere {
                            Section {
                                ForEach(focus.elsewhere) { entry in
                                    LooseEndRow(focus: focus, entry: entry)
                                        .edge(ofThread: entry.paceID, named: entry.name, inList: true)
                                }
                            }
                        }
                    }
                }
                if part != .answers {
                    Section { AheadBelow(focus: focus, place: isNearlyEmpty ? .alone : .below).padding(.top, 8) }
                        .modifier(BareRow())
                }
            }
            .listSectionMargins(.horizontal, margin)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(InboxSize.gap)
        .contentMargins(.top, pile == nil ? 6 : 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .animation(.unlessStill(), value: (entries + focus.elsewhere).map(\.id))
        .accessibilityIdentifier("loose-ends")
    }

    private var dimming: Dimming { Dimming(isDone: isDone) }
    /// Without the pile, which was there before.
    private var arriving: Arrives { Arrives(places.isStacked ? focus.arrival : nil) }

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

/// One of them, to tick off, with the thread it comes from.
struct LooseEndRow: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let entry: Attention.Entry

    private var isTicked: Bool { focus.isTicked(entry) }
    /// Another device may have to answer a question, which nobody can tick off.
    private var canTick: Bool { entry.kind == .loose }
    /// One for this device needs no sign of it.
    private var devices: [Device] { focus.elsewhere.contains { $0.id == entry.id } ? entry.devices : [] }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { act() } label: {
                Image(systemName: canTick ? isTicked ? "checkmark.circle.fill" : "circle" : entry.kind.symbol)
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
                Button { act() } label: {
                    LinkedWords(entry.text, entry.links)
                        .colours(of: entry)
                        .strikethrough(isTicked)
                        .foregroundStyle(isTicked ? Shade.softWords : .words)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .accessibilityAddTraits(canTick ? .isToggle : [])
                .accessibilityValue(canTick ? isTicked ? "1" : "0" : "")
                .accessibilityIdentifier("loose-end")
                .opensLinks(of: entry, shell: focus.shell)
                threadLine
            }
            DeviceSigns(devices: devices)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .frame(minHeight: InboxSize.target)
        .contentShape(.rect)
        .listRowBackground(Rectangle().fill(Shade.paper))
        .sensoryFeedback(.success, trigger: isTicked) { !$0 && $1 }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !isTicked, canTick { ways }
        }
        .contextMenu {
            if isTicked {
                Button("Open thread", systemImage: "arrow.up.right") { open(entry) }
            } else {
                EntryActions(focus: focus, entry: entry, open: open)
            }
        }
    }

    private func act() {
        if !canTick {
            open(entry)
        } else if isTicked {
            focus.untick(entry, on: model.board)
        } else {
            focus.tick(entry, on: model.board)
        }
    }

    /// Where it comes from, which leads there.
    private var threadLine: some View {
        Button { open(entry) } label: {
            HStack(spacing: 8) {
                ThreadTile(id: entry.paceID, name: entry.name, side: 20)
                Text(entry.isWorkers ? "\(entry.name), \(entry.title)" : entry.name)
            }
                .font(.subheadline)
                .foregroundStyle(Shade.softWords)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Easier to hit than the line is high, without moving anything.
                .padding(.top, 4)
                .padding(.bottom, 14)
                .contentShape(.rect)
        }
        .padding(.top, -2)
        .padding(.bottom, -14)
        .accessibilityHint("Opens the thread")
        .accessibilityIdentifier("loose-end-thread")
    }

    @ViewBuilder
    private var ways: some View {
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
}

/// Something in the list that's no row of it.
struct BareRow: ViewModifier {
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
