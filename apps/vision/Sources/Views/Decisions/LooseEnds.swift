import SwiftUI

/// Small things only the person can do, to tick off as in Reminders. One that's
/// ticked stays for a moment, and a second tap takes the tick off again.
struct LooseEnds<Card: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let entries: [Attention.Entry]
    let part: InboxPage.Part
    @ViewBuilder let card: Card

    var body: some View {
        List {
            if part != .answers {
                Section { card }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if part != .card {
                Section {
                    ForEach(entries) { row($0) }
                } footer: {
                    footer
                }
            }
            if part == .all, places.isStacked {
                SnoozedLine()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(InboxSize.gap)
        .contentMargins(.top, 6, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: InboxSize.measure + 40)
        .animation(.default, value: entries.map(\.id))
        .accessibilityIdentifier("loose-ends")
    }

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
                Button("Open the thread", systemImage: "arrow.up.right") { open(entry) }
            } else {
                EntryActions(focus: focus, entry: entry, open: open)
            }
        }
    }

    @ViewBuilder
    private func ways(_ entry: Attention.Entry) -> some View {
        Button("Hand back", systemImage: "arrowshape.turn.up.left.fill") {
            focus.give(
                entry.act(.handBack), to: entry, saying: "Back to \(entry.name)", on: model.board)
        }
        .tint(.orange)
        if let decisions = model.board.decisions, let thread = model.board.thread(entry.threadID) {
            let quick = QuickSnooze(thread, decisions: decisions, at: .now)
            Button {
                Task {
                    await model.board.perform(
                        .quickSnooze(projectID: thread.projectID, pullRequest: nil), on: thread)
                }
            } label: {
                Label("Later", systemImage: "clock")
            }
            .tint(.indigo)
            .accessibilityHint(quick.title)
        }
    }

    private func open(_ entry: Attention.Entry) {
        guard let server = model.activeProfileID else { return }
        places.open(
            ThreadReference(
                profileID: server, threadID: entry.threadID, projectID: entry.projectID))
    }

    private var footer: some View {
        HStack {
            Text("Hold or swipe for more")
            Spacer()
            if !focus.ticks.isEmpty {
                Button("Clear") { focus.clearTicks() }
                    .buttonStyle(
                        RoomyButtonStyle(
                            width: InboxSize.target, height: InboxSize.target,
                            alignment: .trailing)
                    )
                    .fontWeight(.semibold)
                    .foregroundStyle(Shade.link)
                    .accessibilityHint("Takes what's ticked off out of view")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Shade.softWords)
        .frame(minHeight: InboxSize.target)
    }
}
