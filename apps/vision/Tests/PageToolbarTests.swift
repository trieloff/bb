import Foundation
import Testing

@testable import BBVision

/// Plugins offer their buttons late. Those of the last time have their places until then.
@MainActor
struct PageToolbarTests {
    private let memory: UserDefaults
    private let name = "PageToolbarTests-\(UUID().uuidString)"

    init() throws { memory = try #require(UserDefaults(suiteName: name)) }

    private func item(_ id: String, isOn: Bool = false) -> PageToolbar.Item {
        .init(
            id: id, title: id.capitalized, icon: nil, symbol: "waveform", isOn: isOn, isDisabled: false,
            isDestructive: false, hasLabel: false)
    }

    private func toolbar() -> PageToolbar { PageToolbar(server: "p", memory: memory) }

    @Test func keepsThePlacesOfTheLastTime() {
        let first = toolbar()
        #expect(first.items.isEmpty)
        first.receive(.items([item("lamps")]))
        first.receive(.items([item("lamps"), item("talk")]))
        let next = toolbar()
        #expect(next.items.map(\.id) == ["lamps", "talk"])
        // One comes sooner than the other, and neither moves.
        next.receive(.items([item("talk", isOn: true)]))
        #expect(next.items.map(\.id) == ["lamps", "talk"] && next.items[1].isOn)
        #expect(next.expected == ["lamps"])
        // How it was in the middle of something isn't how it begins.
        #expect(toolbar().items.map(\.isOn) == [false, false])
        next.clear()
        #expect(next.items.map(\.id) == ["lamps", "talk"])
    }

    @Test func forgetsWhatIsNotOfferedAnyMore() {
        toolbar().receive(.items([item("lamps"), item("talk")]))
        let next = toolbar()
        next.receive(.items([item("talk")]))
        next.giveUp()
        #expect(next.items.map(\.id) == ["talk"] && toolbar().items.map(\.id) == ["talk"])
        let last = toolbar()
        last.giveUp()
        #expect(last.items.isEmpty && toolbar().items.isEmpty)
    }

    @Test func runsWhatWasPressedTooEarly() {
        toolbar().receive(.items([item("talk")]))
        let next = toolbar()
        var ran: [PageToolbar.Press] = []
        next.onLatePress = { ran.append($0) }
        #expect(next.waits(next.items[0], choice: nil))
        next.receive(.items([item("talk")]))
        next.receive(.items([item("talk", isOn: true)]))
        #expect(ran == [.init(id: "talk", choice: nil)])
        #expect(!next.waits(next.items[0], choice: nil))
    }
}

/// The projects on the page for a new thread.
struct ProjectChipsTests {
    private let projects = ["a", "b", "c", "d", "e", "f"]

    @Test func beginsWithThoseUsedLast() {
        let tiles = ProjectChips.arranged(projects, recent: ["d", "x", "b"], chosen: "b", placed: [], count: 4)
        #expect(tiles == ["d", "b", "a", "c"])
        #expect(ProjectChips.arranged(projects, recent: ["d"], chosen: "f", placed: [], count: 3) == ["f", "d", "a"])
    }

    @Test func keepsEachWhereItIs() {
        let placed = ["d", "b", "a", "c"]
        #expect(ProjectChips.arranged(projects, recent: ["c", "f"], chosen: "b", placed: placed, count: 4) == placed)
        #expect(
            ProjectChips.arranged(projects, recent: ["c"], chosen: "f", placed: placed, count: 4) == ["d", "b", "a", "f"])
        // One that's gone leaves its place to the next.
        #expect(
            ProjectChips.arranged(["a", "c", "d", "e"], recent: ["e"], chosen: "a", placed: placed, count: 4)
                == ["d", "a", "c", "e"])
    }
}
