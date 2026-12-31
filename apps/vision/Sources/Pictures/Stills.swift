import CryptoKit
import SwiftUI

/// A film or a model as it looks where it doesn't move.
struct Still: Equatable, Sendable {
    /// Nil for one nobody could draw. The sign of what it is stands for it, then.
    var file: URL?
    /// How wide it is for its height.
    let shape: Double
    /// How long a film goes on, if that's known.
    var seconds: Int?
}

/// The stills the device made. They stay, so that a film needn't come again for its tile.
enum Stills {
    struct Key: Hashable, Sendable {
        /// Whose server it's from.
        let profileID: String
        /// What it's called there.
        let name: String

        fileprivate var place: URL {
            let hash = SHA256.hash(data: Data(name.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
            return Stills.folder(of: profileID).appending(path: hash)
        }
    }

    private struct Facts: Codable {
        let shape: Double
        let seconds: Int?
    }

    private static let side = 900.0
    /// How many are kept.
    private static let most = 400

    fileprivate static func folder(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "stills/\(name ?? "server")")
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: folder(of: profileID))
    }

    @concurrent
    static func kept(_ key: Key) async -> Still? {
        let picture = key.place.appending(path: "still")
        guard let data = try? Data(contentsOf: key.place.appending(path: "facts")),
            let facts = try? JSONDecoder().decode(Facts.self, from: data),
            FileManager.default.fileExists(atPath: picture.path)
        else { return nil }
        return Still(file: picture, shape: facts.shape, seconds: facts.seconds)
    }

    /// Makes one of a file that's here, and keeps it if there was something to draw.
    @concurrent
    static func make(of file: URL, _ showing: Showing, as key: Key) async -> Still {
        var facts = Facts(shape: showing.shape, seconds: nil)
        var picture: Data?
        if showing == .film, let film = await MovieReader.facts(of: file) {
            let seconds = Int(film.length.components.seconds)
            facts = Facts(shape: film.shape, seconds: seconds)
            // Many begin in the dark.
            picture = await MovieReader.still(of: file, fitting: side, at: min(1, Double(seconds) / 3))?
                .jpegData(compressionQuality: 0.8)
        } else if showing == .model {
            // What's behind it stays free, for light and dark.
            picture = await ModelStudio.shared.still(of: file, side: side)
        }
        guard let picture else { return Still(shape: facts.shape, seconds: facts.seconds) }
        do {
            try FileManager.default.createDirectory(at: key.place, withIntermediateDirectories: true)
            let place = key.place.appending(path: "still")
            try picture.write(to: place, options: .atomic)
            try JSONEncoder().encode(facts).write(to: key.place.appending(path: "facts"), options: .atomic)
            clear(folder(of: key.profileID))
            return Still(file: place, shape: facts.shape, seconds: facts.seconds)
        } catch {
            return Still(shape: facts.shape, seconds: facts.seconds)
        }
    }

    /// How a recording goes, which is kept beside the stills.
    @concurrent
    static func wave(_ key: Key) async -> Wave? {
        guard let data = try? Data(contentsOf: key.place.appending(path: "wave")) else { return nil }
        return try? JSONDecoder().decode(Wave.self, from: data)
    }

    @concurrent
    static func keep(_ wave: Wave, as key: Key) async {
        guard let data = try? JSONEncoder().encode(wave) else { return }
        try? FileManager.default.createDirectory(at: key.place, withIntermediateDirectories: true)
        try? data.write(to: key.place.appending(path: "wave"), options: .atomic)
        clear(folder(of: key.profileID))
    }

    /// Lets go of the oldest.
    private static func clear(_ folder: URL) {
        let all = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        guard let all, all.count > most else { return }
        let dated = all.map {
            ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        for (old, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(all.count - most) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}

/// Tells a film or a model from a picture: over its still, or instead of one.
struct ShowingSign: View {
    let showing: Showing
    var seconds: Int?
    /// How large it is, for one that only comes once it's tapped.
    var bytes: Int?
    let hasStill: Bool
    /// Whether there's little room.
    var isSmall = false

    var body: some View {
        ZStack {
            switch showing {
            case .picture: EmptyView()
            case .film where hasStill:
                Image(systemName: "play.fill")
                    .font(isSmall ? .footnote : .title2)
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background(.black.opacity(0.5), in: .circle)
                if let seconds, !isSmall { corner { Text(Self.length(seconds)).monospacedDigit() } }
            case .model where hasStill: corner { Image(systemName: showing.symbol) }
            case .film, .model, .recording:
                VStack(spacing: 6) {
                    Image(systemName: showing.symbol).font(isSmall ? .body : .largeTitle)
                    if let bytes, !isSmall {
                        Text(Int64(bytes), format: .byteCount(style: .file)).font(.footnote)
                    }
                }
                .foregroundStyle(Shade.softWords)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var side: Double { isSmall ? 28 : 52 }

    private func corner(@ViewBuilder _ sign: () -> some View) -> some View {
        sign()
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.black.opacity(0.6), in: .capsule)
            .padding(isSmall ? 4 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    /// "0:12"
    static func length(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}
