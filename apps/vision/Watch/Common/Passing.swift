import Foundation

/// What the watch makes of the queue, in the app and on the face.
extension Attention {
    /// Each coordinator with what it wants, those that want something first,
    /// then those at work.
    func paces(of coordinators: [ServerLink.Coordinator]) -> [Pace] {
        let working = Set(coordinators.filter { $0.isWorking == true }.map(\.id))
        let sorted = coordinators.sorted {
            let (one, other) = (working.contains($0.id), working.contains($1.id))
            if one != other { return one }
            return ($0.title ?? $0.id).localizedStandardCompare($1.title ?? $1.id)
                == .orderedAscending
        }
        return paces(sorted.map { ($0.id, $0.hours) }, working: working)
    }
}

extension Attention.Entry {
    /// Whose water the card has.
    var ownerID: String { coordinator?.threadID ?? threadID }
}

extension Attention.Stop {
    /// Things that lie together on a card belong to nobody.
    var ownerID: String? { if case .one(let entry) = self { entry.ownerID } else { nil } }
}

/// The week's water, of all and of each coordinator.
struct WristWater: Equatable, Sendable {
    let all: WaterLayers
    let own: [String: WaterLayers]
    /// "148 open, most for less than two weeks"
    let spoken: String?

    init?(_ water: Water, at date: Date) {
        guard let all = WaterLayers(water, at: date) else { return nil }
        self.all = all
        own = water.groups.keys.reduce(into: [:]) { $0[$1] = WaterLayers(water, of: $1, at: date) }
        spoken = water.lines.spoken(at: water.minutes(at: date))
    }

    /// Away from the main thread, as a watch takes a moment for it.
    @concurrent
    nonisolated static func read(_ answer: Data, at date: Date = .now) async -> WristWater? {
        (try? ServerLink.water(in: answer)).flatMap { WristWater($0, at: date) }
    }
}
