import SwiftUI

extension Attention.Stop {
    /// The one it's about; nil for things of several.
    var threadID: String? { if case .one(let entry) = self { entry.threadID } else { nil } }

    /// Whose water belongs to it; nil for things of several.
    var paceID: String? {
        guard case .one(let entry) = self else { return nil }
        return entry.paceID
    }
}

extension [Pace] {
    /// The coordinators that want nothing.
    func others(than stops: [Attention.Stop]) -> [Pace] {
        let asking = Set(stops.compactMap(\.paceID))
        return filter { !asking.contains($0.id) }
    }
}

extension ThreadBoard {
    func water(of stop: Attention.Stop) -> WaterPart? { stop.paceID.flatMap { water(of: [$0]) } }

    /// Those of the thread that asks, for what answers it. What waits may be there before the
    /// threads are.
    func colours(of entry: Attention.Entry) -> SkyColours {
        SkyColours(hue: cover(of: entry.threadID, named: entry.projectName ?? entry.name).hue)
    }
}

extension View {
    /// The suggested answer looks as it does in the thread that asks.
    func colours(of entry: Attention.Entry) -> some View { modifier(EntryColours(entry: entry)) }
}

private struct EntryColours: ViewModifier {
    @Environment(AppModel.self) private var model
    let entry: Attention.Entry

    func body(content: Content) -> some View { content.colours(of: model.board.colours(of: entry)) }
}

/// How far a strip was moved sideways, for the next one to go on from there: small
/// things are in a list, and everything else isn't.
final class PilePlace {
    var x = 0.0
    var selection: Attention.Stop.ID?
}

/// What waits, side by side over the card.
struct PileStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let focus: InboxFocus
    let paces: [Pace]
    let place: PilePlace
    let open: (Attention.Entry) -> Void
    @State private var position: ScrollPosition

    private static let margin = 16.0

    init(
        focus: InboxFocus, paces: [Pace], place: PilePlace, open: @escaping (Attention.Entry) -> Void
    ) {
        self.focus = focus
        self.paces = paces
        self.place = place
        self.open = open
        _position = State(initialValue: ScrollPosition(x: place.x))
    }

    var body: some View {
        let others = paces.others(than: focus.stops)
        VStack(alignment: .leading, spacing: 6) {
            FirstToken().padding(.horizontal, Self.margin)
            ScrollViewReader { strip in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(focus.stops) { stop in
                            Button { focus.go(to: stop.id) } label: {
                                AttentionChip(
                                    stop: stop, water: model.board.water(of: stop),
                                    isSelected: stop.id == focus.selection)
                            }
                            .buttonStyle(.plain)
                            .lightsUp(in: .rect(cornerRadius: 16))
                            .contentShape(.contextMenuPreview, .rect(cornerRadius: 16))
                            .holdsActions(of: stop, focus: focus, open: open)
                            .accessibilityIdentifier("pile-\(stop.name)")
                            if stop.id == lastOfFirst { Divider().frame(height: 44) }
                        }
                        if !others.isEmpty {
                            Button { places.choose(.projects) } label: {
                                OthersChip(paces: others, water: model.board.water(of: others.map(\.id)))
                            }
                                .buttonStyle(.plain)
                                .lightsUp(in: .rect(cornerRadius: 16))
                                .accessibilityHint("Shows the coordinators")
                                .accessibilityIdentifier("pile-others")
                        }
                    }
                    .padding(.horizontal, Self.margin)
                    // One that's back pushes the others aside.
                    .animation(.unlessStill(.snappy(duration: 0.25)), value: focus.returned)
                }
                .scrollPosition($position)
                .scrollIndicators(.hidden)
                // An iPhone Duo has the time and its buttons at the side.
                .clipped()
                .onScrollGeometryChange(for: Double.self) {
                    $0.contentOffset.x + $0.contentInsets.leading
                } action: { _, x in place.x = x }
                .onChange(of: focus.selection, initial: true) { _, id in
                    guard let id, id != place.selection else { return }
                    withAnimation(place.selection == nil || reducesMotion ? nil : .smooth) {
                        strip.scrollTo(id, anchor: .center)
                    }
                    place.selection = id
                }
                .onChange(of: focus.returned) { _, id in
                    guard let id else { return }
                    withAnimation(.unlessStill(.smooth)) { strip.scrollTo(id, anchor: .center) }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What waits")
    }

    /// Where those of the one asked for end, and the rest begins.
    private var lastOfFirst: Attention.Stop.ID? {
        guard let first = places.inboxFirst?.threadID else { return nil }
        let own = focus.stops.filter { $0.entries.contains { $0.belongs(to: first) } }
        return own.count < focus.stops.count ? own.last?.id : nil
    }
}

/// Says whose things are in front, and puts them back in line.
struct FirstToken: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places

    var body: some View {
        if let first = places.inboxFirst {
            let name = (model.board.title(of: first) ?? "This thread").withoutCoordinator
            Button {
                withAnimation(.unlessStill()) { places.inboxFirst = nil }
            } label: {
                HStack(spacing: 8) {
                    ThreadTile(id: first.threadID, name: name, side: 20)
                    Text("\(name) first").lineLimit(1)
                    Image(systemName: "xmark").font(.footnote.bold())
                }
                .font(.subheadline.bold())
                .foregroundStyle(Shade.link)
                .padding(.leading, 10)
                .padding(.trailing, 14)
                .frame(minHeight: 36)
                .background(Shade.linkGround, in: .capsule)
                .contentShape(.rect.inset(by: (36 - InboxSize.target) / 2))
                .lightsUp(in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name) comes first. Put everything back in order")
            .accessibilityIdentifier("inbox-first")
        }
    }
}

/// What waits, one below the other at the side of a wide window.
struct PileList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let open: (Attention.Entry) -> Void

    var body: some View {
        let paces = model.board.paces
        let others = paces.others(than: focus.stops)
        // While another thread is in its place, a tap on it leads back.
        let shown = places.isInboxAway ? nil : focus.selection
        let chosen = Binding { shown } set: { id in
            if id == focus.selection { places.returnToChosen() }
            focus.go(to: id)
            places.uncoverThread()
        }
        List(selection: chosen) {
            if places.inboxFirst != nil {
                FirstToken().selectionDisabled().listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(focus.stops) { stop in
                PileRow(stop: stop)
                    .readiesThread(stop.threadID)
                    .holdsActions(of: stop, focus: focus, open: open)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { dismissal(of: stop) }
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(stop.id == shown ? Shade.hollow : Shade(.clear))
                            .background { UnframedRow() })
            }
            .listRowSeparator(.hidden)
            Section {
                if showsOthers(others) {
                    Button { places.choose(.projects) } label: {
                        OthersRow(paces: others)
                    }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pile-others")
                        .listRowBackground(Color.clear)
                }
                SnoozedLine(focus: focus, hasTimeline: hasTimeline).listRowBackground(Color.clear)
            }
            .selectionDisabled()
            .listRowSeparator(.hidden)
            if hasTimeline {
                Section { UpNextView(focus: focus, place: .list).modifier(BareRow()) }.selectionDisabled()
            }
        }
        .listStyle(.sidebar)
        .environment(\.threadsPlace, .list(.inbox))
        .accessibilityIdentifier("pile")
        .animation(.unlessStill(), value: focus.stops.map(\.id))
        .refreshedByPulling { await model.board.refreshAll() }
    }

    /// A page of the Inbox has it below what waits. A thread in its place has no room for it.
    private var hasTimeline: Bool { places.answersInThreads && places.isInboxInThread }

    /// On a Mac there's only their water, as the line at the bottom of the window has the numbers.
    private func showsOthers(_ others: [Pace]) -> Bool {
        #if targetEnvironment(macCatalyst)
            model.board.water(of: others.map(\.id)) != nil
        #else
            !others.isEmpty
        #endif
    }

    @ViewBuilder
    private func dismissal(of stop: Attention.Stop) -> some View {
        if case .one(let entry) = stop, entry.kind == .ready,
            let choice = entry.choices.first(where: { $0.id == "handBack" })
        {
            Button(choice.title, systemImage: choice.symbol) {
                focus.take(choice, for: entry, on: model.board, open: open)
            }
        }
    }
}

/// The system frames the row that has the keyboard, though its ground already says
/// which one is in front. SwiftUI only has a way to leave that out for its own
/// views, not for a list's rows.
private struct UnframedRow: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Finder() }
    func updateUIView(_ view: UIView, context: Context) { (view as? Finder)?.unframe() }

    private final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            unframe()
        }

        func unframe() {
            var parent = superview
            while let view = parent, !(view is UICollectionViewCell) { parent = view.superview }
            parent?.focusEffect = nil
        }
    }
}

private struct PileRow: View {
    @Environment(AppModel.self) private var model
    let stop: Attention.Stop

    /// Only read here: if the list did it for each row, and the row went as it changed, SwiftUI
    /// would look for it past the end of the list and end the app.
    private var water: WaterPart? { model.board.water(of: stop) }

    /// What it's about: there's more room for it than in a chip.
    private func line(at now: Date) -> String {
        guard case .one(let entry) = stop, entry.kind != .stuck else { return stop.brief(at: now) }
        return entry.short ?? entry.text
    }

    var body: some View {
        HStack(spacing: 10) {
            StopTile(stop: stop, side: 30)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stop.kind.spoken)
                // The name says the same.
                .accessibilityHidden(stop.kind == .loose)
            VStack(alignment: .leading, spacing: 1) {
                Text(stop.label).bold()
                TimelineView(.everyMinute) { time in
                    Text(line(at: time.date))
                        .font(.subheadline)
                        .foregroundStyle(Shade.softWords)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let water { SmallWater(part: water, width: 56, height: 26) }
        }
        .foregroundStyle(Shade.words)
        .frame(minHeight: InboxSize.target)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pile-\(stop.name)")
    }
}

private struct OthersRow: View {
    @Environment(AppModel.self) private var model
    let paces: [Pace]

    private var water: WaterPart? { model.board.water(of: paces.map(\.id)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if !targetEnvironment(macCatalyst)
                HStack(spacing: 6) {
                    Text(paces.count == 1 ? "1 other" : "\(paces.count) others").bold()
                    Text(Word.atWork(paces.count { $0.state == .working })).foregroundStyle(Shade.softWords)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(Shade.softWords)
                        .accessibilityHidden(true)
                }
            #endif
            if let water {
                WaterPiece(part: water).frame(height: 56).clipShape(.rect(cornerRadius: 8))
            }
        }
        .foregroundStyle(Shade.words)
        .padding(.vertical, 6)
        .contentShape(.rect)
        #if targetEnvironment(macCatalyst)
            .accessibilityElement()
            .accessibilityLabel(paces.count == 1 ? "1 other" : "\(paces.count) others")
        #else
            .accessibilityElement(children: .combine)
        #endif
        .accessibilityHint("Shows the coordinators")
    }
}
