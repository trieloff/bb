import SwiftUI
import UniformTypeIdentifiers

/// A picture or a recording of the screen.
protocol Shot {
    var made: Date { get }
    /// How long it goes on; nil for a picture.
    var length: Duration? { get }
}

extension Shot {
    /// What VoiceOver calls it. Its name only has the time of day.
    var words: String {
        let what = length.map {
            "Screen recording, " + $0.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
        return (what ?? "Screenshot") + ", " + made.when(from: .now, in: .sentence)
    }

    /// How Photos writes it on one.
    var time: String? {
        length.map { $0.formatted(.time(pattern: $0 < .seconds(3600) ? .minuteSecond : .hourMinuteSecond)) }
    }
}

/// One in the folder where a Mac puts them.
struct ShotFile: Shot, Equatable, Identifiable, Sendable {
    let url: URL
    let made: Date
    /// When something was last written to it.
    let changed: Date?
    /// How wide it is for its height.
    let shape: Double
    let length: Duration?

    var id: String { url.path }
}

/// The folder with a Mac's screenshots. The person chooses it once, and the app remembers
/// it by a bookmark that lets it read there and nothing else. It only looks while the tray
/// is open.
@MainActor
@Observable
final class ShotFolder {
    private(set) var shots: [ShotFile] = []
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var watch: DispatchSourceFileSystemObject?
    @ObservationIgnored private var look: Task<Void, Never>?
    @ObservationIgnored private var openings = 0

    private static let key = "screenshotFolder"

    /// What finds them, given those there were; a test has it wait.
    private let find: @Sendable (URL, [ShotFile]) async throws -> [ShotFile]

    init(
        settings: UserDefaults = .standard,
        finding find: @escaping @Sendable (URL, [ShotFile]) async throws -> [ShotFile] = {
            try await Shots.newest(in: $0, knowing: $1)
        }
    ) {
        (self.settings, self.find) = (settings, find)
    }

    isolated deinit { close() }

    /// Remembers what the person chose. The system's panel has let the app in there.
    func keep(_ folder: URL) throws {
        let isIn = folder.startAccessingSecurityScopedResource()
        defer { if isIn { folder.stopAccessingSecurityScopedResource() } }
        #if targetEnvironment(macCatalyst)
            let options: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]
        #else
            let options: URL.BookmarkCreationOptions = []
        #endif
        settings.set(try folder.bookmarkData(options: options), forKey: Self.key)
    }

    private func chosen() -> URL? {
        guard let kept = settings.data(forKey: Self.key) else { return nil }
        #if targetEnvironment(macCatalyst)
            let options: URL.BookmarkResolutionOptions = .withSecurityScope
        #else
            let options: URL.BookmarkResolutionOptions = []
        #endif
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: kept, options: options, bookmarkDataIsStale: &isStale)
        else { return nil }
        if isStale { try? keep(folder) }
        return folder
    }

    /// Reads what's there, and goes on for as long as it's open. Throws if the app can't
    /// get in, as when nothing was chosen yet or the folder is gone.
    func open() async throws {
        close()
        guard let folder = chosen() else { throw CocoaError(.fileNoSuchFile) }
        self.folder = folder
        let opening = openings
        let isIn = folder.startAccessingSecurityScopedResource()
        defer { if isIn { folder.stopAccessingSecurityScopedResource() } }
        // Before looking, for nothing to come in between.
        let file = Darwin.open(folder.path, O_EVTONLY)
        guard file >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let watch = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: .write, queue: .main)
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.lookAgain() } }
        watch.setCancelHandler { Darwin.close(file) }
        self.watch = watch
        watch.activate()
        let found = try await find(folder, [])
        // The person may have closed it meanwhile.
        guard opening == openings else { return }
        shots = found
        // One may be on its way there already, and nothing tells when it has arrived.
        lookAgain()
    }

    func close() {
        openings += 1
        look?.cancel()
        watch?.cancel()
        (look, watch, folder) = (nil, nil, nil)
        shots = []
    }

    /// A file comes under another name first, and the system may mark it a moment later. A
    /// recording that goes to another disk takes longer to be all there.
    private func lookAgain() {
        look?.cancel()
        look = Task { [weak self] in
            for pause in [0.1, 0.9, 2, 4, 8, 16] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let folder = self?.folder, let known = self?.shots,
                    let found = try? await self?.find(folder, known)
                else { return }
                guard !Task.isCancelled, let self, self.folder == folder else { return }
                if found != shots { shots = found }
            }
        }
    }

    func picture(of shot: ShotFile, fitting side: Double) async -> UIImage? {
        guard let folder else { return nil }
        let isIn = folder.startAccessingSecurityScopedResource()
        defer { if isIn { folder.stopAccessingSecurityScopedResource() } }
        return shot.length == nil
            ? await PictureReader.image(in: shot.url, fitting: side)
            : await MovieReader.still(of: shot.url, fitting: side)
    }

    /// What reads one to be sent, for whenever it's its turn.
    func reader(of shot: ShotFile) -> @Sendable () async throws -> MessageFile {
        let folder = folder
        return { try await Shots.file(shot, in: folder) }
    }
}

/// How screenshots and recordings of the screen are told from other files.
enum Shots {
    /// What one sends is nearly always minutes old, and one at a time.
    static let most = 12
    /// The system marks them with it, whatever the language names them in.
    static let mark = "com.apple.metadata:kMDItemIsScreenCapture"
    /// Recordings have one of their own.
    static let recordingMark = "com.apple.metadata:kMDItemIsScreenRecording"

    /// The newest first. Those that are `known` and haven't changed aren't read again.
    @concurrent
    static func newest(
        in folder: URL, knowing known: [ShotFile] = [], most: Int = Shots.most
    ) async throws -> [ShotFile] {
        let isIn = folder.startAccessingSecurityScopedResource()
        defer { if isIn { folder.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .contentTypeKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
        .compactMap { url -> (url: URL, made: Date, changed: Date?, isMovie: Bool)? in
            guard let values = try? url.resourceValues(forKeys: keys), let made = values.creationDate,
                let type = values.contentType
            else { return nil }
            let isMovie = type.conforms(to: .movie)
            guard isMovie || type.conforms(to: .image) else { return nil }
            return (url, made, values.contentModificationDate, isMovie)
        }
        .sorted { $0.made > $1.made }
        var shots: [ShotFile] = []
        // One after the other, as most of a full desktop is never looked at.
        for (url, made, changed, isMovie) in files {
            guard shots.count < most else { break }
            try Task.checkCancellation()
            guard isMarked(url, with: mark) || isMovie && isMarked(url, with: recordingMark) else { continue }
            if let same = known.first(where: { $0.url == url && $0.made == made && $0.changed == changed }) {
                shots.append(same)
            } else if isMovie {
                // One that isn't all there yet has no length.
                guard let facts = await MovieReader.facts(of: url) else { continue }
                shots.append(
                    ShotFile(url: url, made: made, changed: changed, shape: facts.shape, length: facts.length))
            } else if let shape = PictureReader.shapeNow(of: url) {
                shots.append(ShotFile(url: url, made: made, changed: changed, shape: shape, length: nil))
            }
        }
        return shots
    }

    static func isMarked(_ file: URL, with mark: String) -> Bool {
        var value = [UInt8](repeating: 0, count: 256)
        let count = getxattr(file.path, mark, &value, value.count, 0, 0)
        guard count > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: Data(value[..<count]), format: nil)) as? Bool == true
    }

    @concurrent
    static func file(_ shot: ShotFile, in folder: URL?) async throws -> MessageFile {
        let isIn = folder?.startAccessingSecurityScopedResource() == true
        defer { if isIn { folder?.stopAccessingSecurityScopedResource() } }
        if shot.length != nil {
            let type = UTType(filenameExtension: shot.url.pathExtension) ?? .quickTimeMovie
            return try await MessageFile.reading(shot.url, of: type, named: shot.url.lastPathComponent)
        }
        guard let data = try? Data(contentsOf: shot.url) else { throw MessageFile.Unfit.unreadable }
        return try await file(
            data, name: shot.url.lastPathComponent,
            type: UTType(filenameExtension: shot.url.pathExtension) ?? .png)
    }

    /// The same for a picture that has been read.
    @concurrent
    static func file(_ data: Data, name: String, type: UTType) async throws -> MessageFile {
        var (data, type) = (data, type)
        if SharedPicture.isNeeded(for: type), let picture = await SharedPicture.converting(data) {
            (data, type) = (picture.data, picture.type)
        }
        if data.count > SharedMovie.limit { throw MessageFile.Unfit.tooLarge }
        return MessageFile(
            name: SharedPicture.name(name, for: type),
            type: type.preferredMIMEType ?? "image/png", data: data)
    }
}
