import SwiftUI

/// All of the app: the card that's first, those after it, and the coordinators.
struct WristView: View {
    @Environment(WristDesk.self) private var desk
    @Environment(\.scenePhase) private var phase

    /// How often to ask what waits, only while someone looks.
    private static let pause = Duration.seconds(10)

    var body: some View {
        @Bindable var desk = desk
        ZStack {
            NavigationStack(path: $desk.path) {
                content
                    .navigationDestination(for: WristDesk.Place.self) { place in
                        switch place {
                        case .mates: MatesPage()
                        case .mate(let id): MatePage(id: id)
                        }
                    }
            }
                // Undo stands alone, and what was open is still there after it.
                .opacity(desk.sent == nil ? 1 : 0)
                .disabled(desk.sent != nil)
                .accessibilityHidden(desk.sent != nil)
            if let sent = desk.sent { SentView(sent: sent) }
        }
        .alert(
            "That didn’t work", isPresented: .init { desk.failure != nil } set: { _ in desk.failure = nil }
        ) {
        } message: {
            Text(desk.failure ?? "")
        }
        .onOpenURL { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            (items?.first { $0.name == "entry" }?.value).map(desk.go)
        }
        .task(id: phase) {
            desk.isSeen(phase == .active)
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
                Label("Can’t reach bb", systemImage: "wifi.slash")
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

/// One card per page. The Crown reads a long one to its end and then goes on.
private struct Pages: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        @Bindable var desk = desk
        let stops = desk.stops
        let paces = desk.paces
        TabView(selection: $desk.page) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                StopPage(
                    stop: stop, place: stops.count > 1 ? "\(index + 1) of \(stops.count)" : nil,
                    pace: stop.pace(among: paces)
                )
                .tag(WristDesk.Page.stop(stop.id))
            }
            FlockPage(paces: paces).tag(WristDesk.Page.flock)
        }
        .tabViewStyle(.verticalPage)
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
                            Image(systemName: "wifi.slash").accessibilityLabel("Can’t reach bb")
                        }
                        Text(Self.words(for: time, at: now.date))
                    }
                    .foregroundStyle(Shade.softWords)
                }
            }
            .wristFont(.small)
        }
    }

    static func words(for time: Date, at now: Date) -> String {
        let moment = time.moment(from: now)
        return Calendar.current.isDate(time, inSameDayAs: now)
            ? "At \(moment)" : moment.prefix(1).uppercased() + moment.dropFirst()
    }
}
