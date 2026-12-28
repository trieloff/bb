import Foundation

/// How long a coordinator's issues or threads took until they were closed: one
/// value for each of the last 14 days, the median of what was closed that day.
struct Pace: Hashable, Sendable, Identifiable {
    enum State: Hashable, Sendable {
        case resting, working
        /// The most urgent thing it wants.
        case waiting(Attention.Entry.Kind)
    }

    /// The coordinator's thread.
    let id: String
    /// Nil for a day on which nothing was closed. The oldest comes first.
    var hours: [Double?]
    var state = State.resting

    /// "Closed after 1.2 days", on the last day anything was.
    var caption: String? {
        hours.last { $0 != nil }?.map { "Closed after \(Self.duration(hours: $0))" }
    }

    static func duration(hours: Double) -> String {
        if hours < 1 { return "\(max(1, Int((hours * 60).rounded()))) min" }
        if hours < 36 { return "\(Int(hours.rounded())) h" }
        return "\((hours / 24).formatted(.number.precision(.fractionLength(0...1)))) days"
    }
}

extension Attention {
    /// Every coordinator with what it wants, the most urgent first.
    func paces(
        _ lines: [(id: String, hours: [Double?])], working: Set<String>
    ) -> [Pace] {
        var wants: [String: Entry] = [:]
        for entry in entries.sorted(by: Entry.comesBefore) {
            for id in Set([entry.threadID, entry.coordinator?.threadID].compactMap(\.self))
            where wants[id] == nil {
                wants[id] = entry
            }
        }
        let paces = lines.map { line -> (Pace, Int) in
            let entry = wants[line.id]
            return (
                Pace(
                    id: line.id, hours: line.hours,
                    state: entry.map { .waiting($0.kind) }
                        ?? (working.contains(line.id) ? .working : .resting)),
                entry?.rank ?? 9
            )
        }
        return paces.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
    }
}
