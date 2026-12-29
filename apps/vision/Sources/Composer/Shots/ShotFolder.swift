import SwiftUI
import UniformTypeIdentifiers

/// A picture of the screen, in the folder where a Mac puts them.
struct ShotFile: Equatable, Identifiable, Sendable {
    let url: URL
    let made: Date
    /// How wide it is for its height.
    let shape: Double

    var id: String { url.path }

    /// What VoiceOver calls it. Its name only has the time of day.
    var words: String { "Screenshot, " + made.formatted(.relative(presentation: .named)) }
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

    /// What finds them; a test has it wait.
    private let find: @Sendable (URL) async throws -> [ShotFile]

    init(
        settings: UserDefaults = .standard,
        finding find: @escaping @Sendable (URL) async throws -> [ShotFile] = { try await Shots.newest(in: $0) }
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
        let found = try await find(folder)
        // The person may have closed it meanwhile.
        guard opening == openings else { return }
        shots = found
    }

    func close() {
        openings += 1
        look?.cancel()
        watch?.cancel()
        (look, watch, folder) = (nil, nil, nil)
        shots = []
    }

    /// A file comes under another name first, and the system may mark it a moment later.
    private func lookAgain() {
        look?.cancel()
        look = Task { [weak self] in
            for pause in [0.1, 0.9] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let folder = self?.folder,
                    let found = try? await self?.find(folder)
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
        return await PictureReader.image(in: shot.url, fitting: side)
    }

    /// What reads one to be sent, for whenever it's its turn.
    func reader(of shot: ShotFile) -> @Sendable () async throws -> MessageFile {
        let folder = folder
        return { try await Shots.file(shot, in: folder) }
    }
}

/// How screenshots are told from other files.
enum Shots {
    /// What one sends is nearly always minutes old, and one at a time.
    static let most = 12
    /// The system marks them with it, whatever the language names them in.
    static let mark = "com.apple.metadata:kMDItemIsScreenCapture"

    /// The newest first.
    @concurrent
    static func newest(in folder: URL, most: Int = Shots.most) async throws -> [ShotFile] {
        let isIn = folder.startAccessingSecurityScopedResource()
        defer { if isIn { folder.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentTypeKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        return files.compactMap { url -> (URL, Date)? in
            guard let values = try? url.resourceValues(forKeys: keys), let made = values.creationDate,
                values.contentType?.conforms(to: .image) == true
            else { return nil }
            return (url, made)
        }
        .sorted { $0.1 > $1.1 }
        // One after the other, as most of a full desktop is never looked at.
        .lazy.compactMap { url, made in
            guard isMarked(url), let shape = PictureReader.shapeNow(of: url) else { return nil }
            return ShotFile(url: url, made: made, shape: shape)
        }
        .prefix(most).map(\.self)
    }

    static func isMarked(_ file: URL) -> Bool {
        var value = [UInt8](repeating: 0, count: 256)
        let count = getxattr(file.path, mark, &value, value.count, 0, 0)
        guard count > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: Data(value[..<count]), format: nil)) as? Bool == true
    }

    @concurrent
    static func file(_ shot: ShotFile, in folder: URL?) async throws -> MessageFile {
        let isIn = folder?.startAccessingSecurityScopedResource() == true
        defer { if isIn { folder?.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: shot.url) else { throw MessageFile.Unfit.unreadable }
        return try await file(
            data, name: shot.url.lastPathComponent,
            type: UTType(filenameExtension: shot.url.pathExtension) ?? .png)
    }

    /// The same for one that has been read.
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
