import SwiftUI

/// The coordinators the Decisions plugin knows, with their threads.
struct CoordinatorsTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .coordinators) { _ in CoordinatorList() }
    }
}

private struct CoordinatorList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @AppStorage("coordinatorOrder") private var order = CoordinatorOrder.hardest
    /// Unread ones keep their place until the person leaves the list.
    @State private var opened: Set<String> = []
    /// Beside the list, where an iPhone Duo has its buttons and the time.
    @State private var sides = Sides()

    var body: some View {
        let board = model.board
        let decisions = board.decisions ?? Decisions()
        let attention = board.desk.attention
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: attention, at: board.time)
        let coordinators = order.sort(
            lists.coordinators, decisions, attention, opened: opened, at: board.time)
        let paces = board.paces
        let byID = Dictionary(paces.map { ($0.id, $0) }) { first, _ in first }
        ThreadList(tab: .coordinators, families: coordinators) {
            if !lists.coordinators.isEmpty {
                Section {
                    FlockRow(
                        paces: paces, working: lists.coordinators.count(where: \.isWorking),
                        questions: questions(attention, of: decisions), sides: sides)
                }
                // The lines go from one edge to the other.
                .listSectionMargins([.top, .horizontal], 0)
                Section {
                    ThreadRows(
                        families: coordinators, style: .working, places: lists.places, paces: byID)
                } header: {
                    OrderMenu(order: $order)
                }
            }
        }
        .listStyle(.insetGrouped)
        .onGeometryChange(for: Sides.self) {
            Sides(leading: $0.safeAreaInsets.leading, trailing: $0.safeAreaInsets.trailing)
        } action: { sides = $0 }
        .onChange(of: places.threads[.coordinators]?.threadID, initial: true) { _, id in
            guard let id, let thread = board.threads.first(where: { $0.id == id }) else { return }
            if decisions.hasNews(thread, at: board.time) { opened.insert(id) }
        }
        .onChange(of: places.tab) { _, tab in
            if tab != .coordinators, places.threads[.coordinators] == nil { opened = [] }
        }
        .overlay {
            if lists.coordinators.isEmpty {
                ListStatus {
                    ContentUnavailableView(
                        "No coordinators", systemImage: AppTab.coordinators.symbol,
                        description: board.decisions == nil ? Text("Needs the Decisions plugin") : nil)
                }
            }
        }
    }

    private func questions(_ attention: Attention?, of decisions: Decisions) -> Int {
        (attention?.entries ?? []).count { entry in
            entry.kind == .question
                && [entry.threadID, entry.coordinator?.threadID].contains { id in
                    id.map { decisions.coordinators[$0] != nil } ?? false
                }
        }
    }
}

/// What a list keeps clear of at its sides.
private struct Sides: Equatable, Sendable {
    var leading = 0.0
    var trailing = 0.0
}

/// All coordinators' lines together, with how many there are.
private struct FlockRow: View {
    @Environment(AppPlaces.self) private var places
    let paces: [Pace]
    /// Also those that wait for the person while others go on.
    let working: Int
    let questions: Int
    let sides: Sides
    @ScaledMetric(relativeTo: .body) private var height = 92.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                let total = Text(paces.count == 1 ? "1 coordinator" : "\(paces.count) coordinators")
                    .fontWeight(.semibold).foregroundStyle(Shade.words)
                Text("\(total), \(working) at work").foregroundStyle(Shade.softWords)
                Spacer(minLength: 0)
                if questions > 0 { questionButton }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: RowSize.least)
            if paces.contains(where: \.hasLine) {
                Flock(paces: paces)
                    .frame(height: height)
                    .padding(.leading, -sides.leading)
                    .padding(.trailing, -sides.trailing)
                    .accessibilityHidden(true)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private var questionButton: some View {
        Button { places.choose(.inbox) } label: {
            HStack(spacing: 4) {
                Image(systemName: Attention.Entry.Kind.question.symbol)
                Text(questions, format: .number).monospacedDigit()
            }
            .fontWeight(.semibold)
            .foregroundStyle(Shade.asking)
            .frame(minWidth: RowSize.least, minHeight: RowSize.least, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(questions == 1 ? "1 open question" : "\(questions) open questions")
        .accessibilityHint("Shows the Inbox")
    }
}

/// The heading over the coordinators says how they're sorted, and changes it.
private struct OrderMenu: View {
    @Binding var order: CoordinatorOrder

    var body: some View {
        Menu {
            Picker("Sort", selection: $order) {
                ForEach(CoordinatorOrder.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(order.title).font(.title3.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .foregroundStyle(Shade.words)
            .frame(minHeight: RowSize.least)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .padding(.vertical, -10)
        .accessibilityIdentifier("order")
    }
}
