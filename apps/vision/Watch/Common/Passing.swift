import Foundation

/// What the watch makes of the queue, in the app and on the face.
extension Attention {
    /// Each coordinator's line with what it wants, those that want something first,
    /// then those at work.
    func paces(of coordinators: [ServerLink.Coordinator], at now: Date = .now) -> [Pace] {
        let working = Set(coordinators.filter { $0.isWorking == true }.map(\.id))
        let sorted = coordinators.sorted {
            let (one, other) = (working.contains($0.id), working.contains($1.id))
            if one != other { return one }
            return ($0.title ?? $0.id).localizedStandardCompare($1.title ?? $1.id)
                == .orderedAscending
        }
        return paces(sorted.map { ($0.id, $0.hours) }, working: working, at: now)
    }
}

extension Attention.Entry {
    /// Whose line the card has.
    var lineID: String { coordinator?.threadID ?? threadID }

    /// The line as this card has it: it ends in the card's own sign, also where its
    /// coordinator wants something more urgent.
    func pace(among paces: [Pace], at now: Date = .now) -> Pace? {
        guard var pace = paces.first(where: { $0.id == lineID }) else { return nil }
        pace.state = .waiting(kind)
        pace.stillFor = kind == .stuck ? since.span(until: now) : nil
        return pace
    }
}

extension Attention.Stop {
    /// Things that lie together on a card belong to nobody's line.
    func pace(among paces: [Pace], at now: Date = .now) -> Pace? {
        if case .one(let entry) = self { entry.pace(among: paces, at: now) } else { nil }
    }
}
