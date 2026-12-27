import RealityKit
import simd

/// Where everything stands: the nearer, the more it wants of the person. Coordinators
/// at rest are spines on the shelf at the back, those at work stand before it, and
/// those that ask are in front. Around one that's open are its threads, and before
/// each what it made.
enum Shelf {
    enum Distance: Hashable, Sendable { case near, middle, far }

    /// Something that stands in the volume.
    enum Piece: Hashable, Sendable {
        /// A coordinator, or a project without one.
        case station(String)
        /// A thread that works for it.
        case worker(String)
        case work(String)
    }

    struct Pose: Equatable, Sendable {
        var place: SIMD3<Float>
        /// Around the upright axis, in radians.
        var turn: Float = 0
        /// Back from upright, in radians.
        var tilt: Float = 0
        var scale: Float = 1

        /// Seen from the edge, as on a shelf.
        var isSpine: Bool { turn == Shelf.spine }

        var transform: Transform {
            Transform(
                scale: .init(repeating: scale),
                rotation: simd_quatf(angle: turn, axis: [0, 1, 0])
                    * simd_quatf(angle: -tilt, axis: [1, 0, 0]),
                translation: place)
        }
    }

    /// A thread of the open coordinator, with what it made.
    struct Column: Equatable, Sendable {
        /// Nil for what the coordinator made itself, which stands before no other thread.
        var worker: String?
        /// The designs its question is about, which stand up to be chosen from.
        var designs: [String] = []
        /// The rest lies in front of the thread, the latest on top.
        var works: [String] = []

        fileprivate var width: Float {
            max(0.142, Float(designs.count) * Shelf.designStep + 0.004)
        }
    }

    // MARK: - Measures, in meters

    /// A coordinator or a thread.
    static let slab = SIMD3<Float>(0.105, 0.138, 0.012)
    /// What a thread made.
    static let sheet = SIMD3<Float>(0.12, 0.09, 0.005)
    /// How much larger what's in hand is.
    static let handScale: Float = 2.5

    static let floor: Float = -0.16
    /// The two steps: how high each is, and where its middle is in depth. What stands on
    /// one looks over what stands before it, also from straight ahead.
    static let steps: [(height: Float, depth: Float, length: Float)] = [
        (0.11, -0.045, 0.13), (0.215, -0.165, 0.12),
    ]
    static let width: Float = 0.86

    fileprivate static let spine: Float = .pi / 2
    fileprivate static let designStep: Float = 0.124
    /// The room in front of the open coordinator's threads.
    private static let columns: ClosedRange<Float> = -0.26...0.43

    /// More that ask wait among those at work, with their eye open.
    static let mostNear = 4
    static let mostInMiddle = 8

    // MARK: - All of them

    static func poses(of stations: [(id: String, distance: Distance)]) -> [Piece: Pose] {
        func ids(_ distance: Distance) -> [String] {
            stations.filter { $0.distance == distance }.map(\.id)
        }
        let asking = ids(.near)
        let near = Array(asking.prefix(mostNear))
        var middle = Array(asking.dropFirst(mostNear)) + ids(.middle)
        var far = ids(.far)
        if middle.count > mostInMiddle {
            far = Array(middle.dropFirst(mostInMiddle)) + far
            middle = Array(middle.prefix(mostInMiddle))
        }
        var poses = spines(far)
        for (id, x) in spread(middle, by: 0.106) {
            poses[.station(id)] = Pose(place: [x, floor + steps[0].height, steps[0].depth], turn: 0.3)
        }
        for (id, x) in spread(near, by: 0.19) {
            poses[.station(id)] = Pose(place: [x, floor, 0.15], scale: 1.16)
        }
        return poses
    }

    private static func spines(_ ids: [String]) -> [Piece: Pose] {
        // However many there are, they fit.
        let step = min(0.0205, (width - 0.04) / Float(max(ids.count, 1)))
        return Dictionary(
            uniqueKeysWithValues: spread(ids, by: step).map { id, x in
                (.station(id), Pose(place: [x, floor + steps[1].height, steps[1].depth], turn: spine))
            })
    }

    private static func spread(_ ids: [String], by step: Float) -> [(String, Float)] {
        ids.enumerated().map { ($1, (Float($0) - Float(ids.count - 1) / 2) * step) }
    }

    // MARK: - One that's open

    static func poses(
        of stations: [String], open: String, columns: [Column], resting: Set<String> = [],
        held: String? = nil
    ) -> [Piece: Pose] {
        var poses = spines(stations.filter { $0 != open })
        poses[.station(open)] = Pose(place: [-0.35, floor, 0.1], turn: 0.22, scale: 1.16)
        let widths = columns.map(\.width)
        let total = widths.reduce(0, +)
        // Closer together if they'd stand out of the volume.
        let squeeze = min(1, (Self.columns.upperBound - Self.columns.lowerBound) / max(total, 0.001))
        var edge = (Self.columns.lowerBound + Self.columns.upperBound - total * squeeze) / 2
        for (column, width) in zip(columns, widths) {
            let x = edge + width * squeeze / 2
            edge += width * squeeze
            if let worker = column.worker {
                poses[.worker(worker)] = Pose(
                    place: [x, floor + steps[0].height, steps[0].depth],
                    turn: resting.contains(worker) ? 0.42 : 0, scale: 0.92)
            }
            for (id, offset) in spread(column.designs, by: designStep * squeeze) {
                poses[.work(id)] = Pose(
                    place: [x + offset, floor + 0.024, 0.115], tilt: 0.08, scale: 0.95 * squeeze)
            }
            for (index, id) in column.works.enumerated() {
                let below = Float(column.works.count - 1 - index)
                // Lies before the thread, or before its designs.
                let depth: Float = column.designs.isEmpty ? 0.15 : 0.2
                poses[.work(id)] = Pose(
                    place: [
                        x + Float(index) * 0.006, floor + 0.003 + below * 0.0065,
                        depth - Float(index) * 0.01,
                    ], tilt: 1.12, scale: 0.98 * squeeze)
            }
        }
        if let held, poses[.work(held)] != nil {
            poses[.work(held)] = Pose(place: [0.06, floor + 0.035, 0.205], scale: handScale)
        }
        return poses
    }
}
