import SwiftUI

/// The open issues of a project, as the Decisions plugin has them.
struct ProjectIssues: Decodable, Equatable, Sendable {
    /// The project's repository, or the one it was forked from.
    let repo: String?
    let isUpstream: Bool
    let results: [WorkHit]

    /// What a message calls one. In a fork, the number alone would mean another.
    func name(of issue: WorkHit) -> String {
        (isUpstream ? issue.repo : "") + "#\(issue.number)"
    }
}

/// What a new thread may be about: the latest screenshots and recordings of the
/// screen, and the project's open issues.
@MainActor
@Observable
final class ThreadWall {
    enum Tile: Equatable, Identifiable {
        case shot(WallShot)
        case issue(WorkHit, name: String)

        var id: String {
            switch self {
            case .shot(let shot): shot.id
            case .issue(let issue, _): issue.url.absoluteString
            }
        }

        fileprivate var date: Date {
            switch self {
            case .shot(let shot): shot.made
            case .issue(let issue, _): issue.date ?? .distantPast
            }
        }
    }

    let shots = WallShots()
    private(set) var issues: ProjectIssues?
    /// Whether to show what there is. Issues that came in later would move the rest.
    private(set) var isSettled = false
    @ObservationIgnored private let server: PromptServer
    @ObservationIgnored private var known: [String: ProjectIssues] = [:]
    @ObservationIgnored private var project: String?

    /// How long the screenshots wait for the issues.
    private static let patience = Duration.seconds(2)

    init(server: PromptServer) { self.server = server }

    func read(_ project: String) async {
        self.project = project
        issues = known[project]
        isSettled = issues != nil
        let wait = Task {
            try? await Task.sleep(for: Self.patience)
            if !Task.isCancelled, self.project == project { isSettled = true }
        }
        defer { wait.cancel() }
        let answer = await server.issues(of: project)
        if let answer { known[project] = answer }
        guard self.project == project else { return }
        if let answer, answer != issues { issues = answer }
        isSettled = true
    }

    var tiles: [Tile] {
        guard isSettled else { return [] }
        let named = issues.map { all in all.results.map { Tile.issue($0, name: all.name(of: $0)) } }
        return Self.arranged(shots.shots.map(Tile.shot), named ?? [])
    }

    /// The newest first, but no more than two of a kind in a row while there are others: a
    /// busy repository would have the screenshots far below.
    static func arranged(_ shots: [Tile], _ issues: [Tile]) -> [Tile] {
        var (shots, issues) = (shots[...], issues[...])
        var all: [Tile] = []
        var run = 0
        while let shot = shots.first, let issue = issues.first {
            var takesShot = shot.date >= issue.date
            // Above zero, that many shots came last; below, that many issues.
            if takesShot, run >= 2 { takesShot = false }
            else if !takesShot, run <= -2 { takesShot = true }
            all.append(takesShot ? shots.removeFirst() : issues.removeFirst())
            run = takesShot ? max(run, 0) + 1 : min(run, 0) - 1
        }
        return all + shots + issues
    }
}

/// All of it as one grid of equal tiles.
struct WallGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var height = 124.0
    let shell: WebShell
    let composer: Composer
    let wall: ThreadWall
    let width: Double

    private static let gap = 10.0

    static func columns(_ width: Double) -> Int { max(2, Int((width + gap) / 162)) }

    private var offer: String {
        switch wall.shots.access {
        case .unasked, .open: "Screenshots"
        case .limited: "More screenshots"
        case .denied: "Photos is off"
        }
    }

    var body: some View {
        let chosen = composer.chosenShots
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: Self.gap),
                count: typeSize.isAccessibilitySize ? 1 : Self.columns(width)),
            spacing: Self.gap
        ) {
            if wall.shots.access != .open {
                WallTile(height: height, isChosen: false) {
                    wall.shots.ask(for: composer, in: shell)
                } content: {
                    Label(offer, systemImage: "camera.viewfinder")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Shade.link)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHint(wall.shots.access == .denied ? "Opens Settings" : "")
                .accessibilityIdentifier("ask-for-shots")
            }
            ForEach(wall.tiles) { tile in
                switch tile {
                case .shot(let shot):
                    WallTile(height: height, isChosen: chosen.contains(shot.id)) {
                        wall.shots.choose(shot, in: composer)
                    } content: {
                        ShotPicture(
                            shots: wall.shots, shot: shot, height: height, isChosen: chosen.contains(shot.id))
                    }
                    .contextMenu {
                        Button("Hide screenshots", systemImage: "eye.slash") { wall.shots.hide() }
                    }
                    .accessibilityLabel(shot.words)
                    .accessibilityIdentifier("wall-shot")
                case .issue(let issue, let name):
                    WallTile(height: height, isChosen: composer.issues.contains(name)) {
                        composer.toggle(issue: name)
                    } content: {
                        IssueWords(issue: issue)
                    }
                    .contextMenu {
                        Link(destination: issue.url) { Label("Open on GitHub", systemImage: "safari") }
                        ShareLink(item: issue.url)
                    }
                    .accessibilityLabel(IssueWords.spoken(issue))
                    .accessibilityIdentifier("wall-issue")
                }
            }
        }
    }
}

private struct WallTile<Content: View>: View {
    let height: Double
    let isChosen: Bool
    let choose: () -> Void
    @ViewBuilder let content: Content

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        Button(action: choose) {
            content
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background(isChosen ? Shade.linkGround : Shade.paper)
                .boxCorners(16)
                .clipShape(Self.shape)
                .overlay {
                    if isChosen {
                        Self.shape.strokeBorder(Shade.link, lineWidth: 3).inFront(4)
                    } else {
                        Self.shape.strokeBorder(.separator, lineWidth: 0.5)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Shade.link)
                            .background { Circle().fill(.white).padding(1) }
                            .inFront()
                            .padding(7)
                    }
                }
                .contentShape(Self.shape)
                .glowsInFront(in: Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct ShotPicture: View {
    @Environment(\.displayScale) private var displayScale
    let shots: WallShots
    let shot: WallShot
    let height: Double
    let isChosen: Bool
    @State private var image: UIImage?

    var body: some View {
        // Its top says most, as titles are there.
        Color.clear
            .overlay(alignment: .top) {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .lightbox(image, from: .top)
            .overlay(alignment: .bottom) {
                if let time = shot.time {
                    LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 36)
                        .overlay(alignment: .bottomTrailing) {
                            Text(time)
                                .font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(10)
                                // Beside the check mark.
                                .padding(.trailing, isChosen ? 24 : 0)
                        }
                        .inFront()
                }
            }
            .clipped()
            .task(id: shot.id) {
                // A phone's is a good two times as high as it's wide, and fills the width.
                image = await shots.picture(of: shot, fitting: height * 3 * displayScale)
            }
    }
}

private struct IssueWords: View {
    let issue: WorkHit

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(sign: issue.sign.symbol).foregroundStyle(issue.sign.shade)
                Text(verbatim: "#\(issue.number)")
                Spacer(minLength: 4)
                if let date = issue.date { Text(date.when(from: .now)) }
            }
            .font(.footnote)
            .foregroundStyle(Shade.softWords)
            .lineLimit(1)
            Text(issue.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Shade.words)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    static func spoken(_ issue: WorkHit) -> String {
        let date = issue.date.map { ", " + $0.when(from: .now, in: .sentence) } ?? ""
        return "Issue \(issue.number), \(issue.title)\(date)"
    }
}
