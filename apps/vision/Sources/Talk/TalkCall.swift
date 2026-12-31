import Foundation

/// The voice conversation as the Audio plugin describes it; see
/// docs/native-app.md there, and talk.js, which passes it on.
struct TalkCall: Equatable, Sendable {
    enum State: String, Decodable, Sendable {
        case idle, connecting, reconnecting, listening, thinking, speaking, ended, failed

        /// Whatever a newer plugin calls it, the person has to be able to hang up.
        init(from decoder: any Decoder) throws {
            let name = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: name) ?? .listening
        }
    }

    struct Subject: Decodable, Equatable, Sendable {
        let threadId: String
        /// Nil when it's about the thread as a whole.
        let entryId: String?
    }

    struct Line: Decodable, Equatable, Identifiable, Sendable {
        enum Role: String, Decodable, Sendable {
            case user, agent
            /// Something the voice did.
            case action

            init(from decoder: any Decoder) throws {
                let name = try decoder.singleValueContainer().decode(String.self)
                self = Self(rawValue: name) ?? .action
            }
        }
        let id: String
        let role: Role
        let text: String
        /// Whether what the voice did worked.
        let ok: Bool?
    }

    /// An answer the voice gave for the person.
    struct Answer: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let entryId: String
        let label: String
        let to: String
        /// In milliseconds since 1970, as all times here.
        let undoUntil: Double

        func isOpen(at date: Date) -> Bool { Double(date.milliseconds) < undoUntil }
    }

    /// How long it took and what it cost at one moment, to count on from there.
    struct Spend: Decodable, Equatable, Sendable {
        let at, seconds, cost, perMinute: Double
        /// What earlier talks cost since Monday; nil if that isn't known.
        let weekBefore: Double?

        func seconds(at date: Date) -> Double {
            seconds + max(0, Double(date.milliseconds) - at) / 1000
        }

        func cost(at date: Date) -> Double {
            cost + max(0, Double(date.milliseconds) - at) / 60_000 * perMinute
        }

        /// "2:14"
        func time(at date: Date) -> String {
            let seconds = Duration.seconds(Int(seconds(at: date)))
            return seconds.formatted(
                .time(pattern: seconds < .seconds(3600) ? .minuteSecond : .hourMinuteSecond))
        }

        /// "$0.11, this week $1.90", or only the first
        func price(at date: Date, isShort: Bool = false, in locale: Locale = .current) -> String {
            let dollars = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale)
                .presentation(.narrow)
            let cost = cost(at: date)
            guard let weekBefore, !isShort else { return cost.formatted(dollars) }
            return "\(cost.formatted(dollars)), this week \((weekBefore + cost).formatted(dollars))"
        }
    }

    var state: State
    var muted: Bool
    var reason: String?
    var needsSettings: Bool
    var hangsUpAt: Double?
    var provider: String?
    var spend: Spend?
    var subject: Subject?
    var answers: [Answer]
    var lines: [Line] = []
}

extension TalkCall {
    var isLive: Bool {
        switch state {
        case .connecting, .reconnecting, .listening, .thinking, .speaking: true
        case .idle, .ended, .failed: false
        }
    }

    /// Whether anyone can hear the person already.
    var isConnected: Bool {
        switch state {
        case .listening, .thinking, .speaking: true
        default: false
        }
    }

    /// The time and price stand still while there's no connection.
    func clock(at date: Date) -> Date {
        guard !isConnected, let spend else { return date }
        return Date(timeIntervalSince1970: spend.at / 1000)
    }

    /// "Hangs up in 4 min"
    func silence(at date: Date) -> String? {
        guard let hangsUpAt, isLive else { return nil }
        let left = max(0, hangsUpAt - Double(date.milliseconds)) / 1000
        return left > 60
            ? "Hangs up in \(Int((left / 60).rounded(.up))) min"
            : "Hangs up in \(Int(left.rounded(.up))) s"
    }
}

/// What talk.js reports: the call, with only those lines that changed.
struct TalkReport: Decodable, Equatable, Sendable {
    struct Changes: Decodable, Equatable, Sendable {
        /// How many of the oldest lines are gone, how many after them stay as
        /// they are, and what comes after those.
        let dropped, kept: Int
        let added: [TalkCall.Line]

        func applied(to lines: [TalkCall.Line]) -> [TalkCall.Line] {
            Array(lines.dropFirst(dropped).prefix(kept)) + added
        }
    }

    let call: TalkCall
    let lines: Changes

    private enum Key: CodingKey {
        case state, muted, reason, needsSettings, hangsUpAt, provider, spend, subject, answers
        case lines
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        call = TalkCall(
            state: try values.decode(TalkCall.State.self, forKey: .state),
            muted: try values.decode(Bool.self, forKey: .muted),
            reason: try values.decodeIfPresent(String.self, forKey: .reason),
            needsSettings: try values.decode(Bool.self, forKey: .needsSettings),
            hangsUpAt: try values.decodeIfPresent(Double.self, forKey: .hangsUpAt),
            provider: try values.decodeIfPresent(String.self, forKey: .provider),
            spend: try values.decodeIfPresent(TalkCall.Spend.self, forKey: .spend),
            subject: try values.decodeIfPresent(TalkCall.Subject.self, forKey: .subject),
            answers: try values.decode([TalkCall.Answer].self, forKey: .answers))
        lines = try values.decode(Changes.self, forKey: .lines)
    }
}
