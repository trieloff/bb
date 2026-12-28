import SwiftUI

/// The pages bb has besides its threads: the ones of plugins, and settings.
/// Its web app lists them in a rail of icons, which places.js hides, since the
/// app has a sidebar of its own.
@MainActor
@Observable
final class PagePlaces {
    private(set) var all: [Place] = []
    /// Whether the page showing has sections, which only its own sidebar lists.
    var hasSections = false

    struct Place: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        /// The name of one of bb's icons.
        let icon: String?
        let path: String
        /// Whether the person keeps it in view, and not among the rest.
        let isShown: Bool

        var image: String { PageMenuIcon.symbol(for: icon) ?? "puzzlepiece.extension" }
    }

    func receive(_ places: [Place]) { all = places }

    /// Another page is about to load, of the same server.
    func leave() { hasSections = false }
}

/// Where to go besides the threads, for a menu.
struct PlaceMenuItems: View {
    let places: PagePlaces
    let open: (String) -> Void

    var body: some View {
        ForEach(places.all.filter(\.isShown)) { button($0) }
        let others = places.all.filter { !$0.isShown }
        if !others.isEmpty {
            Menu("More pages", systemImage: "ellipsis.circle") { ForEach(others) { button($0) } }
        }
        Button("Settings", systemImage: "slider.horizontal.3") { open("/settings") }
            .keyboardShortcut(",", modifiers: .command)
    }

    private func button(_ place: PagePlaces.Place) -> some View {
        Button(place.title, sign: place.image) { open(place.path) }
    }
}

/// Shows the page's list of sections, where it isn't in view already.
struct SectionsButton: View {
    let shell: WebShell

    var body: some View {
        Button("Sections", systemImage: "list.bullet", action: shell.toggleSections)
    }
}
