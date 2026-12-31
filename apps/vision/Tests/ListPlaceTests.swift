import SwiftUI
import Testing

@testable import BBVision

struct ListPlaceTests {
    @Test(arguments: [
        (CGSize(width: 669, height: 951), nil, ListPlace.over),
        (CGSize(width: 951, height: 669), nil, .beside),
        (CGSize(width: 951, height: 669), .upright, .folded),
        (CGSize(width: 669, height: 951), .across, .folded),
    ] as [(CGSize, Fold.Direction?, ListPlace)])
    func goesByHowTheDuoIsHeld(window: CGSize, fold: Fold.Direction?, place: ListPlace) {
        #expect(ListPlace(in: window, fold: fold) == place)
    }

    @Test func liesOverThePageAboveATalk() {
        #expect(ListPlace(in: CGSize(width: 669, height: 455), fold: .across, hasTalkBelow: true) == .over)
    }

    /// Also while the list is on its way, and with the camera on that side.
    @Test(arguments: [0.0, 62, 180, 320])
    func leavesThePageAsWideAsBesideTheList(inset: Double) {
        #expect(inset + 2 * ListPlace.side(beside: 320, at: inset) == 320)
    }

    @Test func leavesAPageItsRoomBesideAWiderList() { #expect(ListPlace.side(beside: 320, at: 400) == 0) }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
    /// A list and a page as in a tab of an open iPhone Duo, in windows of its size.
    @MainActor
    @Suite(.serialized)
    struct ListAndPageTests {
        @Observable
        final class Seen {
            @ObservationIgnored var widths: Set<Double> = []
            @ObservationIgnored var left = 0.0
            @ObservationIgnored var made = 0
        }

        private struct Page: View {
            @State private var isNew = true
            let seen: Seen

            var body: some View {
                Text(String(repeating: "The tide is in. ", count: 40))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        seen.widths.insert($0.width.rounded())
                        seen.left = $0.minX
                    }
                    .onAppear {
                        if isNew { seen.made += 1 }
                        isNew = false
                    }
            }
        }

        private struct Tab: View {
            let places: AppPlaces
            let seen: Seen
            @State private var list = 320.0

            var body: some View {
                NavigationSplitView(
                    columnVisibility: Binding { places.showsList ? .all : .detailOnly } set: {
                        places.systemShows($0 != .detailOnly, in: .work)
                    }
                ) {
                    Text("Threads")
                } detail: {
                    NavigationStack {
                        Page(seen: seen).modifier(
                            KeepsWidth(
                                isBeside: places.listPlace == .beside, isShown: places.showsList, list: $list))
                    }
                }
                .navigationSplitViewStyle(.balanced)
                .background {
                    LaysList(places: places, tab: .work, isOver: places.listPlace == .over, isShown: places.showsList)
                }
            }
        }

        private static func split(in controller: UIViewController) -> UISplitViewController? {
            controller as? UISplitViewController ?? controller.children.lazy.compactMap(split).first
        }

        /// The list came and went, and each time the page's lines were broken anew.
        @Test(arguments: [
            (ListPlace.over, CGSize(width: 669, height: 951)), (.beside, CGSize(width: 951, height: 669)),
        ])
        func breaksNoLineAnewAsTheListComesAndGoes(place: ListPlace, size: CGSize) async throws {
            let places = AppPlaces(tab: .work)
            places.isStacked = false
            places.putList(place)
            let seen = Seen()
            let staged = try StagedWindow(size: size)
            let host = UIHostingController(rootView: Tab(places: places, seen: seen))
            host.traitOverrides.horizontalSizeClass = .regular
            host.traitOverrides.verticalSizeClass = .regular
            staged.window.rootViewController = host
            staged.window.isHidden = false
            #expect(await soon { Self.split(in: host)?.displayMode != .secondaryOnly && !seen.widths.isEmpty })
            let split = try #require(Self.split(in: host))
            await rest { seen.left }
            let start = seen.left
            seen.widths = []
            for isShown in [false, true, false] {
                places.showsList = isShown
                #expect(await soon { (split.displayMode != .secondaryOnly) == isShown })
                await rest { seen.left }
                #expect(split.preferredSplitBehavior == (place == .over ? .overlay : .tile))
                #expect(places.showsList == isShown)
                #expect(place == .over || isShown ? seen.left == start : seen.left < start)
            }
            #expect(seen.widths.count <= 1, "\(seen.widths)")
            #expect(seen.made == 1)
        }
    }
#endif
