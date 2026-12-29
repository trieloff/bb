import SwiftUI
import WidgetKit

/// All of the app: the talk, below it what waits, and the coordinators.
struct WristView: View {
    @Environment(WristDesk.self) private var desk
    @Environment(WristVoice.self) private var voice
    @Environment(OpenLine.self) private var line
    @Environment(\.scenePhase) private var phase

    /// How often to ask what waits, only while someone looks.
    private static let pause = Duration.seconds(10)

    var body: some View {
        @Bindable var desk = desk
        Group {
            // Undo stands alone. The desk knows where to go on after it.
            if let sent = desk.sent {
                SentView(sent: sent)
            } else {
                NavigationStack(path: $desk.path) {
                    content
                        .navigationDestination(for: WristDesk.Place.self) { place in
                            switch place {
                            case .mates: MatesPage()
                            case .mate(let id): MatePage(id: id)
                            }
                        }
                }
            }
        }
        .fullScreenCover(item: .init { voice.open } set: { if $0 == nil { voice.cancel() } }) { talk in
            NavigationStack { ListeningPage(name: talk.name) }
        }
        .alert(
            "That didn’t work", isPresented: .init { desk.failure != nil } set: { _ in desk.failure = nil }
        ) {
            if desk.unsent != nil {
                Button("Try again") { Task { await desk.sendAgain() } }
                Button("Discard", role: .destructive) { desk.forgetUnsent() }
            }
        } message: {
            let words = desk.unsent.map { "“\($0.text)”" }
            Text([words, desk.failure].compactMap(\.self).joined(separator: "\n"))
        }
        .onOpenURL { desk.open(.init($0)) }
        // From a Live Activity whose link got lost.
        .onContinueUserActivity(NSUserActivityTypeLiveActivity) { _ in desk.open(.first) }
        .task(id: phase) {
            desk.isSeen(phase == .active)
            line.isLowered(phase != .active)
            if phase == .background { line.note("In the background") }
            // The system ends the recording there, and nobody would see it go out.
            if phase == .background { voice.cancel() }
            while phase == .active, !Task.isCancelled {
                await desk.refresh()
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !desk.hasServer || desk.problem == .needsPhone {
            NeedsPhone()
        } else if desk.attention != nil {
            Pages()
        } else if desk.problem == .noQueue {
            ContentUnavailableView(
                "Needs bb-decisions", systemImage: "puzzlepiece.extension.fill")
        } else if desk.problem == .unreachable {
            ContentUnavailableView {
                Label("Can’t reach bb", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Try again") { Task { await desk.refresh() } }
            }
        } else {
            ProgressView()
        }
    }
}

/// The iPhone has the way in, and nothing is typed here.
private struct NeedsPhone: View {
    @Environment(WristDesk.self) private var desk
    @Environment(\.askPhone) private var askPhone

    var body: some View {
        ContentUnavailableView {
            Label("Open bb on your iPhone", systemImage: "iphone")
        } actions: {
            Button("Try again") {
                askPhone()
                Task { await desk.refresh() }
            }
        }
    }
}

/// The talk, then one card per page. The Crown reads a long one to its end and then
/// goes on. What's in the corners belongs to the page in front.
private struct Pages: View {
    @Environment(WristDesk.self) private var desk
    @Environment(OpenLine.self) private var line
    @WristDown private var isDim

    var body: some View {
        @Bindable var desk = desk
        let stops = desk.stops
        TabView(selection: $desk.page) {
            TalkPage().tag(WristDesk.Page.talk)
            ForEach(stops) { stop in
                StopPage(
                    stop: stop, water: stop.ownerID.flatMap { desk.water?.own[$0] })
                .tag(WristDesk.Page.stop(stop.id))
            }
            FlockPage().tag(WristDesk.Page.flock)
        }
        .tabViewStyle(.verticalPage)
        .navigationTitle(title)
        .toolbar {
            if let index = front {
                let kind = stops[index].kind
                ToolbarItem(placement: .topBarLeading) {
                    PlaceSign(
                        symbol: kind.bareSymbol, shade: kind.shade,
                        spoken: "\(kind.spoken), \(index + 1) of \(stops.count)",
                        share: Double(index + 1) / Double(stops.count))
                }
            }
            ToolbarItemGroup(placement: .bottomBar) { bar }
        }
    }

    /// Where the card in front is among all.
    private var front: Int? {
        guard case .stop(let id) = desk.page else { return nil }
        return desk.stops.firstIndex { $0.id == id }
    }

    private var title: String {
        if let front { return desk.stops[front].label }
        if desk.page == .flock { return desk.stops.isEmpty ? "All done" : "All" }
        guard line.isLive else { return "" }
        return desk.stop(about: line.subject)?.name ?? desk.mate(about: line.subject)?.name ?? "bb"
    }

    @ViewBuilder
    private var bar: some View {
        if let front {
            if case .one(let entry) = desk.stops[front] { StopBar(entry: entry).id(entry.id) }
        } else if desk.page == .flock {
            FlockBar()
        } else if line.isLive {
            TalkBar(isDim: isDim)
        } else {
            StartBar()
        }
    }
}

/// When the server last said so, where that isn't just now.
struct ReadAt: View {
    @Environment(WristDesk.self) private var desk
    /// Also if it's fresh.
    var always = false

    private static let old: TimeInterval = 60 * 60

    var body: some View {
        if let time = desk.readAt {
            TimelineView(.everyMinute) { now in
                let isCut = desk.problem == .unreachable
                if always || isCut || now.date.timeIntervalSince(time) > Self.old {
                    HStack(spacing: 5) {
                        if isCut {
                            Image(systemName: "wifi.exclamationmark").accessibilityLabel("Can’t reach bb")
                        }
                        let words = Self.words(for: time, at: now.date)
                        Text(words).accessibilityLabel("Last heard \(words)")
                    }
                    .foregroundStyle(Shade.softWords)
                }
            }
            .wristFont(.small)
        }
    }

    static func words(for time: Date, at now: Date) -> String {
        let moment = time.moment(from: now)
        return moment.prefix(1).uppercased() + moment.dropFirst()
    }
}
