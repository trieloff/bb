import Foundation

/// What the colour in a thread's header is made of. A thread has the same one everywhere
/// and for good, whatever its colour and pictures are.
enum Texture: Int, CaseIterable, Sendable {
    /// Fine grain where the colour changes.
    case grain
    /// Dots of two inks on paper.
    case print
    /// Ribbed glass.
    case ribs
    /// Sheets of paper, each on the one behind it.
    case paper
    /// Thin paint in layers.
    case wash
    /// Chalk, rubbed on.
    case chalk
    /// Stones with joints between them.
    case mosaic
    /// Paper folded into triangles.
    case facets
    /// Stitches of a few yarns.
    case knit

    /// - Parameter createdAt: nil if that isn't known.
    init(threadID: String, createdAt: Date?) {
        // The rest by 12 is taken: letters have their colour from it.
        let place = Int(threadID.steadyHash / 12) % Self.allCases.count
        let isNew = createdAt.map { $0 >= Self.moreSince } ?? false
        self = Self.allCases[isNew ? place : place % Self.first]
    }

    /// A thread from before that keeps the one it had of the first three.
    static let moreSince = Date(timeIntervalSince1970: 1_798_675_200)
    private static let first = 3

    /// Whether the band has no line at its end, as it goes over into what's below.
    func isOpenBelow(_ hasPicture: Bool) -> Bool {
        switch self {
        case .grain: true
        case .print, .ribs: false
        case .paper, .wash, .chalk, .mosaic, .facets, .knit: hasPicture
        }
    }
}

/// The shape of the colour in a thread that has no picture. There are few, so that each can be
/// told from the others where it's small: threads of one project have neighbouring colours.
enum Outline: Int, CaseIterable, Sendable {
    case peak, peakLeft, peakRight, twoPeaks, valley, rising, falling, level

    init(threadID: String) {
        // What the letters' colour and the texture leave of it.
        self = Self.allCases[Int(threadID.steadyHash / 36) % Self.allCases.count]
    }

    /// How high it is, from the left edge to the right one, from 0 to 1.
    var heights: [Float] {
        switch self {
        case .peak: [0, 0, 0.12, 0.62, 1, 0.62, 0.12, 0, 0]
        case .peakLeft: [0.3, 0.92, 0.92, 0.3, 0.04, 0, 0, 0, 0]
        case .peakRight: Self.peakLeft.heights.reversed()
        case .twoPeaks: [0.05, 0.55, 1, 0.55, 0, 0.55, 1, 0.55, 0.05]
        case .valley: [1, 0.96, 0.7, 0.2, 0, 0.2, 0.7, 0.96, 1]
        case .rising: (0..<9).map { Float($0) / 8 }
        case .falling: Self.rising.heights.reversed()
        case .level: .init(repeating: 0.5, count: 9)
        }
    }
}

extension String {
    /// The same on every device and with every launch, unlike `hashValue` (FNV-1a).
    var steadyHash: UInt32 {
        unicodeScalars.reduce(2_166_136_261) { ($0 ^ $1.value) &* 16_777_619 }
    }
}
