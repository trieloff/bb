import SwiftUI

/// A thread's automations, as Mail has messages: what doesn't work first, then what comes next,
/// then what's paused.
struct SideAutomationsView: View {
    @Environment(AppModel.self) private var model
    let room: SideRoom
    @State private var doomed: Automation?
    @State private var showsOlder = false

    var body: some View {
        let board = model.board
        let thread = board.thread(room.thread.threadID)
        let list = thread.map(board.automations) ?? AutomationList([], at: board.time)
        List {
            section("Failed", list.broken)
            section("Next", list.ahead)
            section("Paused", list.paused)
            if !list.older.isEmpty {
                section(nil, showsOlder ? list.older : [])
                Button(showsOlder ? "Fewer" : "\(list.older.count) older") {
                    withAnimation { showsOlder.toggle() }
                }
                .foregroundStyle(Shade.link)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshedByPulling {
            board.agenda.readSoon()
            await board.agenda.read()
        }
        .overlay {
            if list.isEmpty { ContentUnavailableView("No automations", systemImage: Agenda.symbol) }
        }
        .asksToDelete($doomed, in: room)
        .followsAutomations(of: thread)
        .accessibilityIdentifier("automations")
    }

    @ViewBuilder
    private func section(_ title: String?, _ rows: [Automation]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { one in
                    NavigationLink(value: SideRoom.Stop.automation(one.id)) { AutomationRow(one: one) }
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            AutomationRunButton(room: room, one: one).tint(Shade.suggestion)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // It asks first, so the row mustn't go yet.
                            delete(one).tint(.red)
                            AutomationTurnButton(room: room, one: one).tint(.indigo)
                        }
                        .contextMenu {
                            AutomationRunButton(room: room, one: one)
                            AutomationTurnButton(room: room, one: one)
                            Button("Delete…", systemImage: "trash", role: .destructive) { doomed = one }
                        }
                }
            } header: {
                if let title { Text(title) }
            }
        }
    }

    private func delete(_ one: Automation) -> some View {
        Button("Delete", systemImage: "trash") { doomed = one }
    }
}

private struct AutomationRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var side = 30.0
    let one: Automation

    var body: some View {
        let board = model.board
        let name = board.told(one.name)
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: Agenda.symbol)
                    .font(.subheadline)
                    .foregroundStyle(Shade.softWords)
                    .frame(width: side, height: side)
                    .background(Shade.hollow, in: .circle)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).foregroundStyle(Shade.words).learnsNames(in: one.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if board.agenda.busy.contains(one.id) {
                        ProgressView().controlSize(.mini)
                    } else if let next = one.next {
                        Text(next.appointment(from: board.time))
                            .font(.subheadline).monospacedDigit().foregroundStyle(Shade.softWords)
                            .fixedSize()
                    }
                }
                Text(board.reader(of: one)).foregroundStyle(Shade.softWords).font(.subheadline)
                AutomationStanding(one: one).font(.subheadline)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("automation")
        .task(id: board.hasLoaded ? one.threadID : nil) {
            if let id = one.threadID, board.anyThread(id) == nil { board.readThreads([id]) }
        }
    }
}

/// How its last run went, or what's wrong with it.
private struct AutomationStanding: View {
    @Environment(AppModel.self) private var model
    let one: Automation

    var body: some View {
        if let trouble = model.board.trouble(with: one) {
            Text(trouble).foregroundStyle(Shade.alarming).learnsNames(in: one.error)
        } else {
            Text(words).foregroundStyle(Shade.softWords)
        }
    }

    private var words: String {
        if model.board.agenda.isRunning(one) { return Automation.Outcome.running.word }
        guard let outcome = one.outcome else { return "Not run yet" }
        return [outcome.word, one.lastRun?.moment(from: model.board.time)].compactMap(\.self)
            .joined(separator: " ")
    }
}

extension Automation.Outcome {
    var word: String {
        switch self {
        case .running: "Running"
        case .succeeded: "Done"
        case .failed: "Failed"
        case .skipped: "Skipped"
        }
    }
}

extension ThreadBoard {
    /// Whom it writes to.
    func reader(of one: Automation) -> String {
        if one.problem == .isUnreadable { return "Unknown" }
        if one.isScript { return "Script" }
        guard let id = one.threadID else { return "New thread" }
        if let thread = anyThread(id) { return thread.title.withoutCoordinator }
        return others.gone.contains(id) ? "Deleted thread" : "Thread"
    }

    /// What's wrong with it, in a line; nil if nothing is.
    func trouble(with one: Automation) -> String? {
        switch one.problem {
        case .lacksPrompt: "Has no message"
        case .isUnreadable: "Can’t be read"
        case nil: one.isBroken ? one.error.map(trouble) : nil
        }
    }

    /// The plugin's own words, but for what happens most.
    func trouble(_ error: String) -> String {
        if error.hasPrefix("Target thread ") {
            if error.hasSuffix("was archived") { return "Its thread is \(ending.word.lowercased())" }
            if error.hasSuffix("was deleted") || error.hasSuffix("no longer exists") {
                return "Its thread is deleted"
            }
        }
        return told(error.split(whereSeparator: \.isNewline).first.map(String.init) ?? error)
    }
}

// MARK: - What can be done with one

struct AutomationRunButton: View {
    @Environment(AppModel.self) private var model
    let room: SideRoom
    let one: Automation

    var body: some View {
        if one.canRun {
            Button("Run now", systemImage: "play.fill") { room.perform(.run, on: one, model.board) }
                .disabled(model.board.agenda.isRunning(one))
        }
    }
}

struct AutomationTurnButton: View {
    @Environment(AppModel.self) private var model
    let room: SideRoom
    let one: Automation

    var body: some View {
        if one.canTurn(at: model.board.time) {
            Button(one.isOn ? "Pause" : "Resume", systemImage: one.isOn ? "pause.fill" : "play") {
                room.perform(.turn(!one.isOn), on: one, model.board)
            }
        }
    }
}

extension SideRoom {
    /// If it fails, the sidebar says why.
    func perform(
        _ deed: AutomationDeed, on one: Automation, _ board: ThreadBoard,
        then: @escaping () -> Void = {}
    ) {
        Task {
            if let reason = await board.agenda.perform(deed, on: one) { failure = reason } else { then() }
        }
    }
}

extension View {
    func asksToDelete(
        _ doomed: Binding<Automation?>, in room: SideRoom, then: @escaping () -> Void = {}
    ) -> some View {
        modifier(AutomationDeletion(doomed: doomed, room: room, then: then))
    }
}

private struct AutomationDeletion: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var doomed: Automation?
    let room: SideRoom
    let then: () -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Delete “\(doomed.map { model.board.told($0.name) } ?? "")”?",
            isPresented: Binding { doomed != nil } set: { if !$0 { doomed = nil } }, presenting: doomed
        ) { one in
            Button("Delete", role: .destructive) {
                room.perform(.delete, on: one, model.board, then: then)
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
