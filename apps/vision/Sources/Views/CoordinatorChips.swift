import SwiftUI

/// The coordinators that need nobody now, as names one after the other. Those whose projects
/// have something open say so in GitHub's signs. While the person selects several, each has a
/// row of its own, with the list's tick.
struct CoordinatorChips: View {
    @Environment(AppModel.self) private var model
    @Environment(\.editMode) private var editMode
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    @Environment(\.threadOrder) private var order
    @Environment(\.threadsAhead) private var ahead
    @Environment(\.threadsPlace) private var threadsPlace
    @Environment(\.commonBeginning) private var beginning
    @Environment(\.pinDrag) private var pinDrag
    @Environment(\.openURL) private var openURL
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    let families: [ThreadFamily]
    let coordinators: [String: Coordinator]
    var isQuiet = false
    /// The one that's open beside the list.
    let opened: () -> String?
    @State private var frames = Frames()

    /// Where each is, for its menu.
    @MainActor
    final class Frames {
        var places: [String: CGRect] = [:]
    }

    var body: some View {
        if editMode?.wrappedValue.isEditing == true {
            ForEach(families) { family in
                NameRow(family: family, coordinator: coordinators[family.id], isQuiet: isQuiet)
                    .tag(family.id)
            }
        } else {
            names
        }
    }

    private var names: some View {
        OwnHost { place, _ in
            held(at: place)
        } content: {
            Chips(
                families: families, coordinators: coordinators, isQuiet: isQuiet, opened: opened(),
                frames: frames
            )
            .environment(model)
            .environment(\.threadLinks, links)
            .environment(\.threadsAhead, ahead)
            .environment(\.threadsPlace, threadsPlace)
            .environment(\.commonBeginning, beginning)
            .environment(\.pinDrag, pinDrag)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private func held(at place: CGPoint) -> HeldPart? {
        guard let hand, let links,
            let family = families.first(where: { frames.places[$0.id]?.contains(place) == true }),
            let frame = frames.places[family.id]
        else { return nil }
        let thread = family.thread
        let exits = ThreadExits(
            link: links.link(thread), openURL: { openURL($0) },
            openInWindow: supportsMultipleWindows ? { links.openInWindow(thread) } : nil)
        return HeldPart(
            outline: Capsule().path(in: frame.insetBy(dx: 0, dy: ChipLook.margin)),
            menu: hand.menu(for: family, exits, select: nil) { order.next(after: family.id) })
    }
}

/// How a name's capsule lies in what one can touch of it.
private enum ChipLook {
    #if os(visionOS)
        static let margin = 7.0
    #elseif targetEnvironment(macCatalyst)
        static let margin = 2.0
    #else
        static let margin = 4.5
    #endif
    static let gap = 7.0
}

private struct Chips: View {
    let families: [ThreadFamily]
    let coordinators: [String: Coordinator]
    let isQuiet: Bool
    let opened: String?
    let frames: CoordinatorChips.Frames
    nonisolated private static let space = "chips"

    var body: some View {
        FlowLayout(spacing: ChipLook.gap, lineSpacing: 0) {
            ForEach(families) { family in
                Chip(
                    family: family, coordinator: coordinators[family.id], isQuiet: isQuiet,
                    isSelected: opened == family.id
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                    frames.places[family.id] = $0
                }
            }
        }
        // Clear of the section's round corners, which would cut into those of the names.
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(.named(Self.space))
    }
}

private struct Chip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadLinks) private var links
    let family: ThreadFamily
    let coordinator: Coordinator?
    let isQuiet: Bool
    let isSelected: Bool

    var body: some View {
        let thread = family.thread
        Button {
            links?.open(thread)
        } label: {
            NameWords(
                thread: thread, coordinator: coordinator, isQuiet: isQuiet, isSelected: isSelected,
                hasNews: model.board.hasNews(thread)
            )
            .padding(.horizontal, 11)
            .frame(minHeight: RowSize.least - 2 * ChipLook.margin)
            .background(isSelected ? Shade.linkGround : isQuiet ? .hollow : .paper, in: .capsule)
            .padding(.vertical, ChipLook.margin)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        #if os(visionOS)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
        #endif
        .modifier(PinDraggable(id: thread.id))
        .readiesThread(thread.id)
        .modifier(SpokenName(thread: thread, coordinator: coordinator))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { links?.open(thread) }
    }
}

/// The same name where it can be selected.
private struct NameRow: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let coordinator: Coordinator?
    let isQuiet: Bool

    var body: some View {
        NameWords(
            thread: family.thread, coordinator: coordinator, isQuiet: isQuiet, isSelected: false,
            hasNews: model.board.hasNews(family.thread)
        )
        .frame(maxWidth: .infinity, minHeight: RowSize.least, alignment: .leading)
        .modifier(SpokenName(thread: family.thread, coordinator: coordinator))
        .accessibilityAddTraits(.isStaticText)
        .listRowInsets(.vertical, 0)
        .listRowInsets(.horizontal, 20)
    }
}

private struct NameWords: View {
    let thread: ThreadSummary
    let coordinator: Coordinator?
    let isQuiet: Bool
    let isSelected: Bool
    let hasNews: Bool

    var body: some View {
        HStack(spacing: 6) {
            if hasNews { NewsDot() }
            CoordinatorName(name: thread.title.withoutCoordinator)
                .font(.subheadline.weight(.semibold))
                .opacity(isQuiet && !hasNews && !isSelected ? 0.78 : 1)
            if !isQuiet, let coordinator {
                ForEach(CoordinatorFigures(coordinator: coordinator).brief) { CountLabel(count: $0) }
            }
        }
    }
}

private struct SpokenName: ViewModifier {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    let coordinator: Coordinator?

    func body(content: Content) -> some View {
        let board = model.board
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(thread.title)
            .accessibilityValue(
                board.told(
                    coordinator?.spoken(
                        sign: nil, hasNews: board.hasNews(thread), isWorking: false,
                        project: thread.projectName, water: nil) ?? ""))
            .accessibilityIdentifier("coordinator-name")
    }
}

extension ThreadBoard {
    fileprivate func hasNews(_ thread: ThreadSummary) -> Bool { decisions?.hasNews(thread, at: time) ?? false }
}
