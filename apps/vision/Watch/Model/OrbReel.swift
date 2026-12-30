import Foundation
import ImageIO

/// The orb of a talk as pictures, since SwiftUI draws no shaders on watchOS. `Orb/tools/watch.swift`
/// makes them: a file for each state, with all phases at the first level, then at the next.
enum OrbState: String, CaseIterable {
    case connecting, listening, working, speaking, muted

    /// Pictures a second.
    static let rate = 10.0

    /// How many pictures its loop has.
    var phases: Int {
        switch self {
        case .connecting, .working, .speaking: 24
        case .listening: 20
        case .muted: 1
        }
    }

    /// How many ways it has to show how loud it is.
    var levels: Int { self == .listening || self == .speaking ? 4 : 1 }

    var isMoving: Bool { phases > 1 }

    /// The one that says most by itself; the share of the loop is `still` in orb.json.
    var still: OrbFrame {
        switch self {
        case .connecting: .init(phase: 1, level: 0)
        case .listening: .init(phase: 7, level: 1)
        case .working: .init(phase: 3, level: 0)
        case .speaking: .init(phase: 12, level: 2)
        case .muted: .init(phase: 0, level: 0)
        }
    }

    var word: String { rawValue.capitalized }

    /// Several can be true at once.
    @MainActor
    init(_ line: OpenLine) {
        self =
            if line.state != .open {
                .connecting
            } else if line.voice == .doubbleV {
                .speaking
            } else if line.isWorking {
                .working
            } else if line.isMuted {
                .muted
            } else {
                .listening
            }
    }

    func place(of frame: OrbFrame) -> Int { frame.level * phases + frame.phase }
}

struct OrbFrame: Hashable {
    let phase: Int
    let level: Int
}

/// Picks the two pictures to fade between.
struct OrbPicker {
    struct Pick: Equatable {
        let from: OrbFrame
        let to: OrbFrame
        /// How far it is from one to the other.
        let share: Double
    }

    let state: OrbState
    private var beat: Int?
    private var from = 0
    private var to = 0

    init(_ state: OrbState) { self.state = state }

    /// Another level only comes with the next picture, so that it never jumps. It rises at once
    /// and falls by one.
    mutating func pick(at time: TimeInterval, level: Double) -> Pick {
        let place = time * OrbState.rate
        let now = Int(place.rounded(.down))
        if now != beat {
            let nearest = Int((min(1, max(0, level)) * Double(state.levels - 1)).rounded())
            let isNext = beat == now - 1
            from = isNext ? to : nearest
            to = isNext ? max(nearest, from - 1) : nearest
            beat = now
        }
        return Pick(
            from: .init(phase: now % state.phases, level: from),
            to: .init(phase: (now + 1) % state.phases, level: to), share: place - Double(now))
    }
}

/// The pictures of the state in view, each decoded when it's first shown.
@MainActor
final class OrbReel {
    struct Layer {
        let picture: CGImage
        let share: Double
    }

    /// How long one state takes to become the next.
    static let change = 0.45

    private var picker: OrbPicker?
    private var source: CGImageSource?
    private var pictures: [OrbFrame: CGImage] = [:]
    private var shown: [Layer] = []
    private var left: (layers: [Layer], at: TimeInterval)?

    /// What to add up. Without a time it's the still.
    func layers(of state: OrbState, at time: TimeInterval?, level: Double) -> [Layer] {
        if picker?.state != state {
            left = time.flatMap { shown.isEmpty ? nil : (shown, $0) }
            picker = OrbPicker(state)
            pictures = [:]
            source = Bundle.main.url(forResource: "orb-\(state.rawValue)", withExtension: "heic")
                .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
        }
        guard let time, let pick = picker?.pick(at: time, level: level) else {
            left = nil
            shown = layer(state.still, of: state, 1)
            return shown
        }
        shown =
            pick.from == pick.to
            ? layer(pick.from, of: state, 1)
            : layer(pick.from, of: state, 1 - pick.share) + layer(pick.to, of: state, pick.share)
        guard let left else { return shown }
        let way = min(1, max(0, (time - left.at) / Self.change))
        if way == 1 {
            self.left = nil
            return shown
        }
        let share = way * way * (3 - 2 * way)
        return left.layers.map { Layer(picture: $0.picture, share: $0.share * (1 - share)) }
            + shown.map { Layer(picture: $0.picture, share: $0.share * share) }
    }

    private func layer(_ frame: OrbFrame, of state: OrbState, _ share: Double) -> [Layer] {
        if pictures[frame] == nil, let source {
            pictures[frame] = CGImageSourceCreateImageAtIndex(
                source, state.place(of: frame), [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        return pictures[frame].map { [Layer(picture: $0, share: share)] } ?? []
    }
}
