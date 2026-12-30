import Foundation

/// How much a thread did since the person last read it, as the Decisions plugin counts it.
struct SinceRead: Decodable, Equatable, Sendable {
    struct Work: Decodable, Equatable, Sendable {
        let commits, added, removed: Int
    }

    let threadId: String
    /// All the tools it called.
    let calls: Int
    /// How many of them were in each stretch of the time since, each as long.
    let bars: [Int]
    /// With what isn't committed yet; nil without a repository.
    let work: Work?

    /// The same in fewer stretches.
    func bars(_ count: Int) -> [Int] {
        guard count > 0, bars.count > count else { return bars }
        return (0..<count).map { place in
            bars[(place * bars.count / count)..<((place + 1) * bars.count / count)].reduce(0, +)
        }
    }

    var spoken: String {
        var parts = [calls == 1 ? "1 call" : "\(calls) calls"]
        if let work {
            if work.added + work.removed > 0 {
                parts.append("\(work.added) lines added, \(work.removed) removed")
            }
            if work.commits > 0 { parts.append(work.commits == 1 ? "1 commit" : "\(work.commits) commits") }
        }
        return parts.joined(separator: ", ") + " since you read it"
    }
}
