import SwiftUI

/// Threads of Work as tiles, in rows of the list. Selecting several goes through rows with
/// all their words.
struct WorkWall: View {
    @Environment(\.editMode) private var editMode
    enum Kind { case pinned, unread, working }

    let kind: Kind
    let families: [ThreadFamily]
    let places: ThreadLists.Places
    /// Those that stay as they were, though they were read.
    var opened: Set<String> = []
    /// How many there were when the person began to look.
    let begun: Int
    let room: WallPlan.Room
    /// How wide the list is, or 0 while that isn't known.
    let width: Double

    var body: some View {
        if editMode?.wrappedValue.isEditing ?? false {
            WorkRows(families: families, places: places, opened: opened)
        } else {
            // By their place, for a row to stay when others are in it.
            ForEach(Array(plan.enumerated()), id: \.offset) { _, row in
                WallRow(
                    families: Array(families[row.tiles]),
                    below: row.tiles.upperBound == families.count ? 10 : WallMeasure.gap / 2
                ) { tiles($0, in: row) }
            }
        }
    }

    private var plan: [WallPlan.Row] {
        switch kind {
        case .pinned: WallPlan.pinned(families.count, in: room)
        case .unread: WallPlan.kept(begun, of: families.count, in: room) { WallPlan.unread($0, in: room) }
        case .working: WallPlan.kept(begun, of: families.count, in: room) { WallPlan.working($0, in: room) }
        }
    }

    @ViewBuilder
    private func tiles(_ tile: WallTiles, in row: WallPlan.Row) -> some View {
        let families = Array(families[row.tiles])
        switch row.shape {
        case .lead:
            make(tile, families[0], .wide, max(170, min(230, (width - 32) * 0.54)), lines: 2)
        case .strip:
            make(tile, families[0], .wide, 112, lines: 1)
        case .block:
            HStack(alignment: .top, spacing: WallMeasure.gap) {
                ForEach([0, 1], id: \.self) { side in
                    VStack(spacing: WallMeasure.gap) {
                        make(tile, families[side], .half, side == 0 ? 226 : 140)
                        make(tile, families[side + 2], .half, side == 0 ? 140 : 226)
                    }
                }
            }
        case .row:
            let isAlone = families.count == 1
            let size: WorkTile.Size =
                isAlone ? .wide : room.columns == 2 && families.count == 3 ? .third : .half
            let height = kind == .unread ? 176.0 : isAlone ? 150 : size == .third ? 98 : 140
            HStack(spacing: WallMeasure.gap) {
                ForEach(families) { make(tile, $0, size, height, lines: isAlone ? 2 : 0) }
            }
        case .pins:
            let size: WorkTile.Size = families.count == 1 ? .wide : families.count == 2 ? .half : .third
            HStack(spacing: WallMeasure.gap) {
                ForEach(families) { make(tile, $0, size, WallMeasure.pin, lines: families.count == 1 ? 1 : 0) }
            }
        }
    }

    private func make(
        _ tile: WallTiles, _ family: ThreadFamily, _ size: WorkTile.Size, _ height: Double, lines: Int = 0
    ) -> some View {
        tile(family, corner: size.corner) { isSelected in
            WorkTile(
                family: family, place: places.names[family.id] ?? family.thread.projectName,
                opened: family.contains(anyOf: opened) ? opened : [], size: size, height: height * room.scale,
                lines: lines, isPinned: kind == .pinned, isSelected: isSelected)
        }
        .shutsInCorners()
        .accessibilityIdentifier("work-tile")
    }
}

/// Snoozed threads, small and pale, each with when it wakes.
struct SnoozedTiles: View {
    @Environment(\.editMode) private var editMode
    @Environment(\.threadLinks) private var links
    let families: [ThreadFamily]
    let room: WallPlan.Room

    var body: some View {
        if !(editMode?.wrappedValue.isEditing ?? false) {
            let columns = room.small
            ForEach(Array(stride(from: 0, to: families.count, by: columns)), id: \.self) { first in
                let row = Array(families[first..<min(first + columns, families.count)])
                WallRow(
                    families: row, above: first == 0 ? 10 : WallMeasure.gap / 2,
                    below: first + columns >= families.count ? 20 : WallMeasure.gap / 2
                ) { tile in
                    HStack(alignment: .top, spacing: WallMeasure.gap) {
                        ForEach(row) { family in
                            tile(family, corner: 13, isCard: false) {
                                SnoozedTile(family: family, scale: room.scale, isSelected: $0).shutsInCorners()
                            }
                            .accessibilityIdentifier("snoozed-tile")
                        }
                        ForEach(row.count..<columns, id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                }
                .environment(\.threadLinks, links?.withoutPick)
            }
        }
    }
}

private struct SnoozedTile: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.cardSpace) private var cardSpace
    let family: ThreadFamily
    let scale: Double
    let isSelected: Bool

    var body: some View {
        let board = model.board
        let thread = family.thread
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let until = board.decisions?.snoozes[thread.id]?.until
        VStack(alignment: .leading, spacing: 4) {
            WallPicture(threadID: thread.id, cover: board.cover(of: thread))
                .boxCorners(13)
                .frame(height: 54 * scale)
                .opacity(0.6)
                .clipShape(shape)
                .overlay { if isSelected { shape.strokeBorder(Shade.link, lineWidth: 3).inFront(3) } }
                .growsToThread(thread.id, isOpen: places.card == thread.id, in: cardSpace, corner: 13)
            Text(thread.title).foregroundStyle(Shade.words)
            if let until {
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill").imageScale(.small)
                    // A day is as much as fits.
                    Text(until.when(from: board.time, hasClock: Calendar.current.isDate(until, inSameDayAs: board.time)))
                        .monospacedDigit()
                }
                .foregroundStyle(Shade.softWords)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(thread.title)
        .accessibilityValue(
            ["Snoozed", until.map { "until \($0.when(from: board.time, in: .sentence))" }]
                .compactMap(\.self).joined(separator: " "))
        .task(id: board.covers.isMissing) { await board.findPicture(of: thread) }
    }
}

// MARK: - A row of tiles

/// A row of the list with tiles, of which each has its own menu.
struct WallRow<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.cardSpace) private var cardSpace
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    @Environment(\.threadOrder) private var order
    @Environment(\.threadsAhead) private var ahead
    @Environment(\.threadsPlace) private var threadsPlace
    @Environment(\.openURL) private var openURL
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    let families: [ThreadFamily]
    /// The first and the last row of a section keep clear of its round corners, which would cut
    /// into those of the tiles.
    var above = WallMeasure.gap / 2
    var below = WallMeasure.gap / 2
    @ViewBuilder let content: (WallTiles) -> Content
    @State private var frames = WallFrames()

    var body: some View {
        OwnHost { place, _ in
            held(at: place)
        } content: {
            WallTilesHost(frames: frames, content: content)
                .environment(model)
                .environment(places)
                .environment(\.cardSpace, cardSpace)
                .environment(\.threadHand, hand)
                .environment(\.threadLinks, links)
                .environment(\.threadOrder, order)
                .environment(\.threadsAhead, ahead)
                .environment(\.threadsPlace, threadsPlace)
        }
        .listRowInsets(EdgeInsets(top: above, leading: 0, bottom: below, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private func held(at place: CGPoint) -> HeldPart? {
        guard let hand, let links,
            let family = families.first(where: { frames.places[$0.id]?.frame.contains(place) == true }),
            let tile = frames.places[family.id]
        else { return nil }
        let thread = family.thread
        let exits = ThreadExits(
            link: links.link(thread), openURL: { openURL($0) },
            openInWindow: supportsMultipleWindows ? { links.openInWindow(thread) } : nil)
        return HeldPart(
            outline: Path(
                roundedRect: tile.frame.insetBy(dx: -tile.margin, dy: -tile.margin),
                cornerRadius: tile.corner + tile.margin, style: .continuous),
            menu: hand.menu(for: family, exits, select: links.pick.map { pick in { pick(thread) } }) {
                order.next(after: family.id)
            })
    }
}

enum WallMeasure {
    /// Between two tiles, beside each other or not.
    static let gap = 8.0
    /// How high a pinned one is, with room for how busy it was.
    static let pin = 120.0
}

/// Where each tile of a row is, for its menu.
@MainActor
final class WallFrames {
    /// The margin is what a tile has around it while its menu is open.
    fileprivate var places: [String: (frame: CGRect, corner: Double, margin: Double)] = [:]
}

private struct WallTilesHost<Content: View>: View {
    @Environment(AppPlaces.self) private var places
    let frames: WallFrames
    let content: (WallTiles) -> Content

    var body: some View {
        content(
            WallTiles(
                frames: frames, opened: places.isStacked ? nil : places.path(in: .work).first?.threadID,
                grown: places.card)
        )
        .coordinateSpace(.named(WallTiles.space))
    }
}

/// Makes a thread's tile something to open and to hold.
@MainActor
struct WallTiles {
    nonisolated fileprivate static let space = "wall"
    fileprivate let frames: WallFrames
    /// The thread that's open beside the list.
    fileprivate let opened: String?
    /// The one that grew out of its tile.
    fileprivate let grown: String?

    /// - Parameter isCard: whether all of it is on one ground. The words of one that isn't are at
    ///   its corners, so those aren't cut off, and it says itself what the thread grows out of.
    func callAsFunction(
        _ family: ThreadFamily, corner: Double, isCard: Bool = true,
        @ViewBuilder _ content: (_ isSelected: Bool) -> some View
    ) -> some View {
        let isSelected = opened == family.id
        return WallButton(
            family: family, corner: corner, isCard: isCard, isSelected: isSelected, isGrown: grown == family.id,
            frames: frames, content: content(isSelected))
    }
}

private struct WallButton<Content: View>: View {
    @Environment(AppPlaces.self) private var places
    @Environment(\.cardSpace) private var cardSpace
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    @Environment(\.threadOrder) private var order
    let family: ThreadFamily
    let corner: Double
    let isCard: Bool
    let isSelected: Bool
    let isGrown: Bool
    let frames: WallFrames
    let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Button(action: open) { content }
            .buttonStyle(WallButtonStyle())
            .growsToThread(family.id, isOpen: isGrown, in: isCard ? cardSpace : nil, corner: corner)
            .contentShape(shape)
            #if os(visionOS)
                .contentShape(.hoverEffect, shape)
                .hoverEffect(.highlight)
            #endif
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WallTiles.space)) } action: {
                frames.places[family.id] = ($0, corner, isCard ? 0 : WallMeasure.gap / 2)
            }
            .readiesThread(family.id)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityActions {
                if let hand {
                    ForEach([hand.read(family), hand.pin(family)] + hand.park(family) { order.next(after: family.id) }) {
                        DeedButton(deed: $0)
                    }
                }
                if let pick = links?.pick { Button("Select") { pick(family.thread) } }
            }
    }

    private func open() {
        links?.open(family.thread)
        places.noteCard(family.id)
    }
}

private struct WallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.givesWay(configuration.isPressed)
    }
}
