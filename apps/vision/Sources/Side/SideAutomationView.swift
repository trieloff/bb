import SwiftUI

/// One automation: when it runs, what it says and how it went.
struct SideAutomationView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let room: SideRoom
    let id: Automation.ID
    /// Stays when it's over, as the list then leaves it out.
    @State private var last: Automation?
    @State private var text: AutomationText?
    @State private var runs: [AutomationRun]?
    @State private var cursor: String?
    @State private var failure: String?
    /// What the switch is on its way to.
    @State private var turning: Bool?
    @State private var showsAllText = false
    @State private var changing: Automation?
    @State private var doomed: Automation?

    private var board: ThreadBoard { model.board }
    private var one: Automation? { board.agenda.all.first { $0.id == id } ?? last }

    private struct Need: Equatable {
        let one: Automation?
        let isRunning: Bool
        let news: Int?
        let gaps: Int
    }

    var body: some View {
        Group {
            if let one { page(of: one) } else { ContentUnavailableView("Deleted", systemImage: "trash") }
        }
        .task(
            id: Need(
                one: one, isRunning: one.map(board.agenda.isRunning) ?? false,
                news: one.flatMap { board.agenda.news[$0.projectID] },
                gaps: board.agenda.gaps)
        ) {
            guard let one else { return }
            last = one
            await load(one)
        }
        .presentsSheet(item: $changing) { one in
            AutomationSheet(one: one, message: text?.execution?.prompt) { change in
                await board.agenda.perform(.change(change), on: one)
            }
        }
        .asksToDelete($doomed, in: room) {
            last = nil
            if room.stops.last == .automation(id) { room.stops.removeLast() }
        }
        .followsAutomations(of: board.thread(room.thread.threadID))
        .accessibilityIdentifier("automation-page")
    }

    private func page(of one: Automation) -> some View {
        List {
            Section {
                Text(board.told(one.name)).font(.headline).learnsNames(in: one.name)
                if let trouble = board.trouble(with: one) {
                    Label(trouble, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Shade.alarming)
                }
                if one.canTurn(at: board.time) { active(one) }
                if board.agenda.isRunning(one) {
                    LabeledContent("Next", value: "Now")
                } else if let next = one.next {
                    LabeledContent("Next", value: next.when(from: board.time))
                }
                if let words = one.trigger?.words() { LabeledContent("Repeats", value: words) }
                reader(of: one)
            }
            .plainRow()
            Section {
                AutomationRunButton(room: room, one: one)
                if one.trigger != nil, one.isScript || text?.execution?.prompt != nil {
                    Button("Edit…", systemImage: "pencil") { changing = one }
                }
            }
            .foregroundStyle(Shade.link)
            .plainRow()
            message(of: one)
            if let runs, !runs.isEmpty {
                Section("Last runs") {
                    ForEach(runs) { row($0, of: one) }
                    if let cursor {
                        Button("More") { Task { await loadMore(one, after: cursor) } }
                            .foregroundStyle(Shade.link)
                    }
                }
                .plainRow()
            }
            if let failure {
                Text(failure).foregroundStyle(Shade.alarming).plainRow()
            }
            Section {
                Button("Delete…", systemImage: "trash", role: .destructive) { doomed = one }
                    .foregroundStyle(Shade.alarming)
            }
            .plainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshedByPulling { await load(one) }
    }

    private func active(_ one: Automation) -> some View {
        Toggle(
            "Active",
            isOn: Binding {
                turning ?? one.isOn
            } set: { isOn in
                turning = isOn
                Task {
                    if let reason = await board.agenda.perform(.turn(isOn), on: one) { room.failure = reason }
                    turning = nil
                }
            }
        )
        .disabled(turning != nil)
    }

    @ViewBuilder
    private func reader(of one: Automation) -> some View {
        let thread = one.threadID.flatMap(board.anyThread)
        let words = LabeledContent("Writes to") {
            HStack(spacing: 8) {
                if let thread { ThreadTile(id: thread.id, name: thread.title, side: 20) }
                Text(board.reader(of: one))
            }
        }
        if let thread {
            Button { go(to: thread.id, in: thread.projectID) } label: { leading(words) }.buttonStyle(.plain)
        } else if !one.isScript, one.problem != .isUnreadable {
            words
        }
    }

    private func leading(_ words: some View) -> some View {
        HStack(spacing: 8) {
            words
            DetailsChevron()
        }
        .contentShape(.rect)
    }

    // MARK: - What it says

    private static let shortest = 8

    @ViewBuilder
    private func message(of one: Automation) -> some View {
        if let words = (one.isScript ? text?.execution?.script : text?.execution?.prompt)?.nonEmpty {
            let isLong = words.count > 320 || words.count { $0.isNewline } >= Self.shortest
            Section(one.isScript ? "Script" : "Message") {
                Text(one.isScript ? words : board.told(words))
                    .font(one.isScript ? .code(.footnote) : .body)
                    .lineLimit(isLong && !showsAllText ? Self.shortest : nil)
                    .textSelection(.enabled)
                    .learnsNames(in: one.isScript ? nil : words)
                if isLong {
                    Button(showsAllText ? "Less" : "More") { withAnimation(.unlessStill()) { showsAllText.toggle() } }
                        .foregroundStyle(Shade.link)
                }
            }
            .plainRow()
        }
    }

    // MARK: - How it went

    @ViewBuilder
    private func row(_ run: AutomationRun, of one: Automation) -> some View {
        let words = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(run.status.word)
                    .foregroundStyle(run.status == .failed ? Shade.alarming : .words)
                Spacer(minLength: 0)
                Text(Date(milliseconds: run.startedAt).when(from: board.time))
                    .font(.subheadline).monospacedDigit().foregroundStyle(Shade.softWords)
            }
            if let reason = run.reason {
                Text(board.trouble(reason)).font(.subheadline).foregroundStyle(Shade.softWords).lineLimit(2)
                    .learnsNames(in: reason)
            }
        }
        if let id = run.threadId {
            Button { go(to: id, in: one.projectID) } label: { leading(words) }.buttonStyle(.plain)
        } else {
            words
        }
    }

    private func go(to threadID: String, in projectID: String) {
        // What covers the thread goes.
        if !places.hasRoomForDetails { places.showsDetails = false }
        places.follow(
            ThreadReference(
                profileID: room.thread.profileID, threadID: threadID,
                projectID: board.anyThread(threadID)?.projectID ?? projectID))
    }

    private func load(_ one: Automation) async {
        do {
            async let text = board.agenda.text(of: one)
            async let first = board.agenda.runs(of: one)
            let (newText, page) = try await (text, first)
            guard !Task.isCancelled else { return }
            if let newText { self.text = newText }
            if let page, page.runs != runs?.prefix(page.runs.count).map(\.self) || page.runs.isEmpty {
                (runs, cursor) = (page.runs, page.nextCursor)
            }
            failure = nil
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func loadMore(_ one: Automation, after cursor: String) async {
        do {
            guard let page = try await board.agenda.runs(of: one, after: cursor), cursor == self.cursor
            else { return }
            let known = Set((runs ?? []).map(\.id))
            runs = (runs ?? []) + page.runs.filter { !known.contains($0.id) }
            self.cursor = page.nextCursor
        } catch { room.failure = error.localizedDescription }
    }
}

extension View {
    /// Without a ground of its own, as all beside a thread.
    fileprivate func plainRow() -> some View { listRowBackground(Color.clear) }
}

/// Changes its name, its times and what it says.
private struct AutomationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let one: Automation
    /// Nil for a script.
    let message: String?
    /// Answers why it couldn't be done.
    let save: (AutomationChange) async -> String?
    @State private var name: String
    @State private var words: String
    @State private var date: Date
    @State private var draft: CadenceDraft
    @State private var isSaving = false
    @State private var failure: String?
    /// As it was, for nothing to change that the person didn't.
    @State private var firstDate: Date
    private let firstDraft: CadenceDraft

    init(one: Automation, message: String?, save: @escaping (AutomationChange) async -> String?) {
        self.one = one
        self.message = one.isScript ? nil : message
        self.save = save
        var (date, cron) = (Date.now, "")
        switch one.trigger {
        case .once(let time): date = max(date, time)
        case .schedule(let own, _): cron = own
        case nil: break
        }
        firstDraft = CadenceDraft(cron: cron)
        _name = State(initialValue: one.name)
        _words = State(initialValue: message ?? "")
        _date = State(initialValue: date)
        _firstDate = State(initialValue: date)
        _draft = State(initialValue: firstDraft)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Shade.alarming)
                }
                Section { TextField("Name", text: $name).accessibilityIdentifier("automation-name") }
                Section { times }
                if message != nil {
                    Section("Message") {
                        TextField("Message", text: $words, axis: .vertical)
                            .lineLimit(4...)
                            .accessibilityIdentifier("automation-message")
                    }
                }
            }
            // The system's own is too dark on a dark ground.
            .tint(Shade.link)
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { finish() }
                        .disabled(isSaving || change.isEmpty || isUnfinished)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        #if os(visionOS)
            .frame(width: 520, height: 620)
        #else
            .presentationDetents([.large])
        #endif
    }

    // MARK: - Its times

    @ViewBuilder
    private var times: some View {
        if case .schedule(_, let zone) = one.trigger {
            Picker("Repeats", selection: $draft.kind) {
                ForEach(CadenceDraft.Kind.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("automation-repeats")
            switch draft.kind {
            case .minutes:
                steps($draft.minutes, [1, 2, 5, 10, 15, 20, 30], "minute")
            case .hours:
                steps($draft.hours, [1, 2, 3, 4, 6, 8, 12], "hour")
                Picker("Minute", selection: $draft.minute) {
                    ForEach(0..<60) { Text(":" + String(format: "%02d", $0)).tag($0) }
                }
            case .daily, .weekdays: time
            case .weekly:
                Picker("Day", selection: $draft.day) {
                    // Monday first, as in cron's own weekdays.
                    ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { Text(Cadence.day($0)).tag($0) }
                }
                time
            case .other:
                TextField("Cron", text: $draft.cron)
                    .font(.code(.body))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            if draft.kind != .minutes, let place = Automation.Trigger.place(zone) {
                LabeledContent("Time zone", value: place)
            }
        } else {
            DatePicker("Time", selection: $date, in: min(firstDate, .now)...)
        }
    }

    private func steps(_ choice: Binding<Int>, _ usual: [Int], _ unit: String) -> some View {
        Picker("Interval", selection: choice) {
            ForEach(CadenceDraft.steps(usual, with: choice.wrappedValue), id: \.self) {
                Text(Cadence.every($0, unit)).tag($0)
            }
        }
    }

    private var time: some View {
        DatePicker("Time", selection: $draft.time.date, displayedComponents: .hourAndMinute)
            .environment(\.timeZone, Cadence.Time.zone)
    }

    // MARK: - Saving

    private var change: AutomationChange {
        var change = AutomationChange()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name != one.name { change.name = name }
        switch one.trigger {
        case .once: if date != firstDate { change.trigger = .once(date) }
        case .schedule(_, let zone):
            if draft != firstDraft { change.trigger = .schedule(cron: draft.cadence.cron, timeZone: zone) }
        case nil: break
        }
        if let message, words != message { change.agent = .init(prompt: words) }
        return change
    }

    private var isUnfinished: Bool {
        func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
        if case .schedule = one.trigger, isBlank(draft.cadence.cron) { return true }
        return isBlank(name) || (message != nil && isBlank(words))
    }

    private func finish() {
        isSaving = true
        failure = nil
        let change = change
        Task {
            failure = await save(change)
            isSaving = false
            if failure == nil { dismiss() }
        }
    }
}
