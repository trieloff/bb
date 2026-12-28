/// What the colour in a thread's header is made of. A thread has the same one everywhere
/// and for good, whatever its colour and pictures are.
enum Texture: Int, CaseIterable, Sendable {
    /// Fine grain where the colour changes.
    case grain
    /// Dots of two inks on paper.
    case print
    /// Ribbed glass.
    case ribs

    init(threadID: String) {
        // The rest by 12 is taken: letters have their colour from it.
        self = Self.allCases[Int(threadID.steadyHash / 12) % Self.allCases.count]
    }
}

extension String {
    /// The same on every device and with every launch, unlike `hashValue` (FNV-1a).
    var steadyHash: UInt32 {
        unicodeScalars.reduce(2_166_136_261) { ($0 ^ $1.value) &* 16_777_619 }
    }
}
