import Foundation

/// What a thread is known by, wherever it's named: its colour and its picture.
struct ThreadLook: Hashable, Sendable {
    let threadID: String
    /// In OKLCH, from 0 to 359.
    let hue: Int
    /// By its hash; nil while the thread has a drawing instead.
    var picture: String?
    /// When the thread was created, in milliseconds since 1970; nil if the server doesn't say.
    var createdAt: Double?
    /// What it's written in; nil if the server doesn't say.
    var languages: Languages?

    var colours: SkyColours { SkyColours(hue: hue) }

    /// The same as in the app.
    var drawing: ThreadDrawing {
        ThreadDrawing(
            threadID: threadID, createdAt: createdAt.map { Date(timeIntervalSince1970: $0 / 1000) },
            languages: languages)
    }
}

extension ThreadLook: Decodable {
    private enum CodingKeys: String, CodingKey { case threadID = "threadId", hue, picture, createdAt, languages }
}

extension ThreadLook {
    /// For a thread the server says nothing of: the colour its name has everywhere, as the
    /// plugin works it out for a new one. One that's alone needn't be told from others with
    /// that name.
    init(threadID: String, name: String, isAlone: Bool) {
        let hue = Self.hue(of: name)
        self.init(threadID: threadID, hue: isAlone ? hue : Self.hue(hue, within: threadID))
    }

    /// That of the letters in a thread's row.
    static func hue(of name: String) -> Int {
        let part = share(of: name) * 6
        let rest = part - part.rounded(.down)
        let value = 0.7
        let low = value * 0.5
        let falling = value * (1 - 0.5 * rest)
        let rising = value * (1 - 0.5 * (1 - rest))
        let (red, green, blue): (Double, Double, Double) =
            switch Int(part) {
            case 0: (value, rising, low)
            case 1: (falling, value, low)
            case 2: (low, value, rising)
            case 3: (low, falling, value)
            case 4: (rising, low, value)
            default: (value, low, falling)
            }
        return Oklab.hue(red: red, green: green, blue: blue)
    }

    /// Threads of one project are near each other, but not the same.
    static func hue(_ hue: Int, within threadID: String) -> Int {
        (hue + (Int(threadID.steadyHash % 5) - 2) * 15 + 360) % 360
    }

    /// The same for a name each time, on every device. Near ones can't be told apart, so there
    /// are twelve.
    private static func share(of name: String) -> Double { Double(name.steadyHash % 12) / 12 }
}
