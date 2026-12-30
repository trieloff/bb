import Foundation

/// What stands for a thread that has no picture, the same wherever it's shown: the patterns of
/// what it's written in, each as large as its share, and its outline.
struct ThreadDrawing: Hashable, Sendable {
    struct Part: Hashable, Sendable {
        let texture: Texture
        let tenths: Int
    }

    /// The largest first; there's always one.
    let parts: [Part]
    let outline: Outline
    /// Where the pieces of its patterns lie.
    let seed: Int

    /// The one that also lies below the band and frames pictures.
    var texture: Texture { parts[0].texture }

    /// - Parameters:
    ///   - createdAt: nil if that isn't known.
    ///   - languages: nil if the server is too old to say.
    init(threadID: String, createdAt: Date?, languages: Languages?) {
        outline = Outline(threadID: threadID)
        seed = Int(threadID.steadyHash >> 8)
        var parts: [Part] = []
        for share in languages?.shares.prefix(Self.most) ?? [] {
            var texture = share.language.texture(of: threadID)
            // Two of the same couldn't be told apart.
            if parts.contains(where: { $0.texture == texture }) { texture = share.language.pattern }
            parts.append(Part(texture: texture, tenths: share.tenths))
        }
        if parts.isEmpty {
            // A server that says this much has none with a look to keep.
            let since = languages == nil ? createdAt : .distantFuture
            parts = [Part(texture: Texture(threadID: threadID, createdAt: since), tenths: 10)]
        }
        self.parts = parts
    }

    /// Smaller parts couldn't be told where it's small.
    private static let most = 3

    /// Whether the band has no line at its end, as it goes over into what's below.
    func isOpenBelow(_ hasPicture: Bool) -> Bool {
        hasPicture || parts.count == 1 ? texture.isOpenBelow(hasPicture) : false
    }
}

extension Language {
    /// The pattern that only it has.
    var pattern: Texture {
        switch self {
        case .javascript: .cutouts
        case .typescript: .quarters
        case .swift: .feathers
        case .rust: .rust
        case .go: .stones
        case .python: .scales
        case .shell: .scallops
        case .c: .punched
        case .cpp: .bulge
        case .text: .marbled
        case .html: .boxes
        case .data: .cubes
        case .vcl: .craquelure
        case .zig: .flames
        case .sql: .tartan
        case .csharp: .squares
        case .java: .seeds
        case .kotlin: .bars
        case .ruby: .garnets
        case .php: .logCabin
        case .lua: .waves
        case .haskell: .stars
        case .elixir: .flowers
        case .r: .points
        case .terraform: .terrazzo
        case .wasm: .marquetry
        case .lisp: .discs
        case .perl: .pearls
        case .shader: .rubble
        }
    }

    /// Those of the first nine that suit it, too.
    private var others: [Texture] {
        switch self {
        case .javascript: [.print, .paper, .knit]
        case .typescript: [.mosaic, .facets]
        case .swift: [.wash, .paper]
        case .rust: [.grain]
        case .go, .c: [.ribs]
        case .python: [.knit]
        case .shell: [.chalk]
        case .text: [.wash, .chalk, .paper]
        case .html: [.ribs, .facets]
        case .data: [.facets]
        default: []
        }
    }

    /// Its own twice as often as each of the others.
    fileprivate func texture(of threadID: String) -> Texture {
        let choice = [pattern, pattern] + others
        return choice[Int((threadID + rawValue).steadyHash >> 7) % choice.count]
    }
}
