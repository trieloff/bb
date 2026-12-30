import Foundation

/// What code is written in, by the names that the Decisions plugin has for them. Some stand for
/// others like them, as `r` for Julia.
enum Language: String, CaseIterable, Sendable {
    case javascript, typescript, swift, rust, go, python, shell, c, cpp, text, html, data
    case vcl, zig, sql, csharp, java, kotlin, ruby, php, lua, haskell, elixir, r, terraform, wasm
    case lisp, perl, shader
}

/// What a thread is written in, or else its project: up to three languages, the largest first.
struct Languages: Hashable, Sendable {
    struct Share: Hashable, Sendable {
        let language: Language
        let tenths: Int
    }

    let shares: [Share]

    /// Leaves out what this version of the app doesn't know. The order never hangs on where they
    /// came from, so that a thread is drawn the same in the app and on a widget.
    init(tenths: [String: Int]) {
        shares = tenths.compactMap { name, tenths in
            Language(rawValue: name).flatMap { tenths > 0 ? Share(language: $0, tenths: tenths) : nil }
        }
        .sorted { ($1.tenths, $0.language.rawValue) < ($0.tenths, $1.language.rawValue) }
    }

    /// The same, short.
    var tenths: [String: Int] {
        Dictionary(uniqueKeysWithValues: shares.map { ($0.language.rawValue, $0.tenths) })
    }
}

extension Languages: Codable {
    private struct Named: Codable {
        let name: String
        let share: Double
    }

    init(from decoder: any Decoder) throws {
        let named = try decoder.singleValueContainer().decode([Named].self)
        self.init(
            tenths: Dictionary(named.map { ($0.name, Int(($0.share * 10).rounded())) }) { first, _ in first })
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(shares.map { Named(name: $0.language.rawValue, share: Double($0.tenths) / 10) })
    }
}
