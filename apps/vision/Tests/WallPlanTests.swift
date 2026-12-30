import Foundation
import Testing

@testable import BBVision

struct WallPlanTests {
    private let phone = WallPlan.Room(width: 393, scale: 1, isSingle: false)
    private let sidebar = WallPlan.Room(width: 360, scale: 1, isSingle: false)

    private func counts(_ rows: [WallPlan.Row]) -> [Int] { rows.map(\.tiles.count) }

    @Test func fillsEveryRow() {
        let rooms = [
            phone, sidebar, WallPlan.Room(width: 1000, scale: 1, isSingle: false),
            WallPlan.Room(width: 393, scale: 2, isSingle: true),
        ]
        for room in rooms {
            for count in 0...30 {
                for rows in [
                    WallPlan.unread(count, in: room), WallPlan.working(count, in: room),
                    WallPlan.pinned(count, in: room),
                ] {
                    #expect(rows.flatMap { Array($0.tiles) } == Array(0..<count))
                    #expect(rows.allSatisfy { $0.shape != .block || $0.tiles.count == 4 })
                    if room.columns != 2 { #expect(rows.allSatisfy { $0.tiles.count <= room.columns }) }
                }
            }
        }
    }

    @Test func givesTheBusiestMostRoom() {
        #expect((1...8).map { counts(WallPlan.working($0, in: phone)) } == [
            [1], [2], [1, 2], [2, 2], [1, 2, 2], [1, 2, 3], [2, 2, 3], [1, 2, 2, 3],
        ])
        #expect(counts(WallPlan.working(7, in: sidebar)) == [1, 2, 2, 2])
    }

    @Test func putsTheNewestAcross() {
        func shapes(_ count: Int) -> [WallPlan.Shape] { WallPlan.unread(count, in: phone).map(\.shape) }
        #expect(shapes(1) == [.lead])
        #expect(shapes(2) == [.row])
        #expect(shapes(3) == [.lead, .row])
        #expect(shapes(6) == [.lead, .block, .strip])
        #expect(shapes(8) == [.lead, .block, .row, .strip])
    }

    @Test func movesNoTileWhileOneLooks() {
        let calls = ["a": 1, "b": 30, "c": 7]
        #expect(WallPlan.order(["a", "b", "c", "d"], calls: calls) == ["b", "c", "a", "d"])
        // One is gone, one did more, two are new.
        #expect(
            WallPlan.order(["e", "f", "a", "c"], after: ["b", "c", "a"], calls: ["a": 90, "f": 4])
                == ["c", "a", "f", "e"])
    }

    @Test func readsHowMuchAThreadDid() throws {
        let json = """
            {"threadId":"t","since":1,"calls":6,"bars":[1,0,2,0,0,3],
             "work":{"commits":1,"added":12,"removed":3}}
            """
        let read = try JSONDecoder().decode(SinceRead.self, from: Data(json.utf8))
        #expect(read.bars(3) == [1, 2, 3])
        #expect(read.bars(9) == read.bars)
        #expect(read.spoken == "6 calls, 12 lines added, 3 removed, 1 commit since you read it")
    }
}
