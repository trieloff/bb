import SwiftUI

/// Something small that opens large grows into it, and that shrinks back into the small one: a
/// terminal to all its output, a page to a sheet. With Reduce Motion the system fades instead.
///
///     card.grows(call.id, isOpen: opened == call.id, in: space)
///         .presentsSheet(…) { CallSheet(call: call).grown(from: call.id, in: space) }
///
/// Only an iPhone and an iPad do so. A Mac and Apple Vision Pro have their own way with sheets.
extension View {
    /// The small one. `isOpen` says whether it's this one that's open. The system cuts off its
    /// corners from the start, so one without a ground of its own, whose words may be there, has
    /// no `corner`.
    @ViewBuilder
    func grows(
        _ id: some Hashable, isOpen: Bool, in space: Namespace.ID, corner: Double? = GalleryCard.corner
    ) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            modifier(GrowsLarge(id: id, isOpen: isOpen, space: space, corner: corner))
        #else
            self
        #endif
    }

    /// The large one, around all that's in the sheet.
    @ViewBuilder
    func grown(from id: some Hashable, in space: Namespace.ID) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            navigationTransition(.zoom(sourceID: id, in: space))
        #else
            self
        #endif
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
    /// One that's out of sight by the time the large one closes isn't its place any more: that
    /// would fly out over the edge of the screen. Without a place it fades.
    private struct GrowsLarge<ID: Hashable>: ViewModifier {
        let id: ID
        let isOpen: Bool
        let space: Namespace.ID
        let corner: Double?
        @State private var isInSight = true

        private enum Place: Hashable { case nowhere(ID) }

        /// How long the large one takes to go at most. Until then it asks for its place.
        private static var farewell: Duration { .seconds(1) }

        func body(content: Content) -> some View {
            source(content)
                // Only for the one that's open: it would cost something with each step of a scroll.
                .background {
                    if isOpen {
                        Color.clear
                            .onGeometryChange(for: Bool.self) { Sight.isInSight($0) } action: { isInSight = $0 }
                    }
                }
                .task(id: isOpen) {
                    guard !isOpen, !isInSight else { return }
                    try? await Task.sleep(for: Self.farewell)
                    if !Task.isCancelled { isInSight = true }
                }
        }

        @ViewBuilder
        private func source(_ content: Content) -> some View {
            let place = isInSight ? AnyHashable(id) : AnyHashable(Place.nowhere(id))
            if let corner {
                content.matchedTransitionSource(id: place, in: space) {
                    $0.clipShape(.rect(cornerRadius: corner, style: .continuous))
                }
            } else {
                content.matchedTransitionSource(id: place, in: space)
            }
        }
    }
#endif

enum Sight {
    /// Whether at least half of something shows in what it scrolls in.
    @Sendable
    static func isInSight(_ proxy: GeometryProxy) -> Bool {
        let own = CGRect(origin: .zero, size: proxy.size)
        let rooms = [Axis.vertical, .horizontal].compactMap { proxy.bounds(of: .scrollView(axis: $0)) }
        return shows(own, in: rooms)
    }

    static func shows(_ own: CGRect, in rooms: [CGRect]) -> Bool {
        rooms.allSatisfy { room in
            let seen = own.intersection(room)
            guard !seen.isNull else { return false }
            // Of something larger than the screen, as much as fits.
            return seen.width >= min(own.width, room.width) / 2 && seen.height >= min(own.height, room.height) / 2
        }
    }
}
