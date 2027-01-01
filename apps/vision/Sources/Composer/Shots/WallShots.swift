import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// One of the latest screenshots and recordings, wherever the device keeps them.
struct WallShot: Shot, Equatable, Identifiable, Sendable {
    /// The same as in the tray, so what's chosen there is marked here.
    let id: String
    let made: Date
    let length: Duration?
}

/// The latest screenshots and recordings of the screen for the page of a new thread. It looks at
/// nothing until the person asks for them there. A Mac has them in a folder; elsewhere they're in
/// Photos, which the app needs access to, as the system's own picker can't stand among other
/// things.
@MainActor
@Observable
final class WallShots {
    enum Access {
        case unasked, open
        /// Only to those the person chose in Photos.
        case limited
        case denied
    }

    nonisolated static let most = 24

    private(set) var access = Access.unasked
    @ObservationIgnored private let settings: UserDefaults
    #if targetEnvironment(macCatalyst)
        private let folder: ShotFolder
    #else
        private var found: [WallShot] = []
        @ObservationIgnored private var assets: [String: PHAsset] = [:]
        @ObservationIgnored private var watcher: LibraryWatcher?
    #endif

    init(settings: UserDefaults = .standard) {
        self.settings = settings
        #if targetEnvironment(macCatalyst)
            folder = ShotFolder(settings: settings) {
                try await Shots.newest(in: $0, knowing: $1, most: Self.most)
            }
        #endif
    }

    /// Whether the person wants them there, on this device.
    private var isOn: Bool {
        get { settings.bool(forKey: Preference.wallScreenshots) }
        set { settings.set(newValue, forKey: Preference.wallScreenshots) }
    }

    func hide() {
        isOn = false
        close()
        access = .unasked
    }

    #if targetEnvironment(macCatalyst)
        var shots: [WallShot] { folder.shots.map { WallShot(id: $0.id, made: $0.made, length: $0.length) } }

        func open() async {
            guard isOn else { return access = .unasked }
            do {
                try await folder.open()
                access = .open
            } catch {
                access = .unasked
            }
        }

        func close() { folder.close() }

        /// Asks for the folder if it isn't known yet.
        func ask(for composer: Composer, in shell: WebShell) {
            isOn = true
            Task {
                await open()
                guard access != .open else { return }
                ShotFolderPanel.present(for: composer, in: shell) { [self] chosen in
                    guard let chosen, (try? folder.keep(chosen)) != nil else { return isOn = false }
                    Task { await open() }
                }
            }
        }

        func picture(of shot: WallShot, fitting side: Double) async -> UIImage? {
            guard let file = folder.shots.first(where: { $0.id == shot.id }) else { return nil }
            return await folder.picture(of: file, fitting: side)
        }

        func choose(_ shot: WallShot, in composer: Composer) {
            guard let file = folder.shots.first(where: { $0.id == shot.id }) else { return }
            composer.choose(file, in: folder)
        }
    #else
        var shots: [WallShot] { found }

        func open() async {
            guard isOn else { return access = .unasked }
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            switch status {
            case .authorized, .limited:
                access = status == .limited ? .limited : .open
                look()
                if watcher == nil { watcher = LibraryWatcher { [weak self] in self?.look() } }
            case .notDetermined: access = .unasked
            default: access = .denied
            }
        }

        func close() {
            watcher = nil
            assets = [:]
            found = []
        }

        /// The system only asks once. After that, its settings have the switch.
        func ask(for composer: Composer, in shell: WebShell) {
            switch access {
            case .limited:
                guard var presenter = shell.webView.window?.rootViewController else { return }
                while let next = presenter.presentedViewController { presenter = next }
                return PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: presenter)
            case .denied:
                guard let settings = URL(string: UIApplication.openSettingsURLString) else { return }
                return UIApplication.shared.open(settings)
            case .unasked, .open: break
            }
            isOn = true
            Task {
                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                await open()
            }
        }

        private func look() {
            guard access == .open || access == .limited else { return }
            let options = PHFetchOptions()
            options.predicate = NSPredicate(
                format: "(mediaSubtypes & %d) != 0 OR (mediaSubtypes & %d) != 0",
                PHAssetMediaSubtype.photoScreenshot.rawValue, PHAssetMediaSubtype.videoScreenRecording.rawValue)
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.fetchLimit = Self.most
            var latest: [PHAsset] = []
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
                latest.append(asset)
            }
            assets = Dictionary(latest.map { ($0.localIdentifier, $0) }) { first, _ in first }
            let next = latest.map {
                WallShot(
                    id: $0.localIdentifier, made: $0.creationDate ?? .distantPast,
                    length: $0.mediaType == .video ? .seconds(max(1, Int($0.duration.rounded()))) : nil)
            }
            if next != found { found = next }
        }

        func picture(of shot: WallShot, fitting side: Double) async -> UIImage? {
            guard let asset = assets[shot.id] else { return nil }
            return await LibraryReader.picture(of: asset, fitting: side)
        }

        func choose(_ shot: WallShot, in composer: Composer) {
            if composer.chosenShots.contains(shot.id) { return composer.putBack(shot: shot.id) }
            guard let asset = assets[shot.id] else { return }
            composer.attach(shot.length == nil ? "Screenshot" : "Screen recording", shot: shot.id) {
                try await LibraryReader.file(asset)
            }
        }
    #endif
}

#if !targetEnvironment(macCatalyst)
    /// Tells when there's another picture, or one less.
    private final class LibraryWatcher: NSObject, PHPhotoLibraryChangeObserver {
        private let onChange: @MainActor @Sendable () -> Void

        init(onChange: @escaping @MainActor @Sendable () -> Void) {
            self.onChange = onChange
            super.init()
            PHPhotoLibrary.shared().register(self)
        }

        deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

        func photoLibraryDidChange(_ change: PHChange) {
            let onChange = onChange
            Task { @MainActor in onChange() }
        }
    }

    /// Photos answers on threads of its own.
    private enum LibraryReader {
        static func picture(of asset: PHAsset, fitting side: Double) async -> UIImage? {
            await withCheckedContinuation { continuation in
                let options = PHImageRequestOptions()
                // With this, there's only one answer.
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = true
                PHImageManager.default().requestImage(
                    for: asset, targetSize: CGSize(width: side, height: side),
                    contentMode: .aspectFit, options: options
                ) { image, _ in continuation.resume(returning: image) }
            }
        }

        static func file(_ asset: PHAsset) async throws -> MessageFile {
            if asset.mediaType == .video { return try await recording(asset) }
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            let read: (data: Data, type: String?) = try await withCheckedThrowingContinuation { continuation in
                PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) {
                    data, type, _, _ in
                    if let data {
                        continuation.resume(returning: (data, type))
                    } else {
                        continuation.resume(throwing: MessageFile.Unfit.unreadable)
                    }
                }
            }
            let name = PHAssetResource.assetResources(for: asset).first?.originalFilename
            return try await Shots.file(
                read.data, name: name ?? "Screenshot.png", type: read.type.flatMap { UTType($0) } ?? .png)
        }

        private static func recording(_ asset: PHAsset) async throws -> MessageFile {
            let all = PHAssetResource.assetResources(for: asset)
            let original = all.first { $0.type == .video }
            // One that was trimmed is there in full, too.
            guard let shown = all.first(where: { $0.type == .fullSizeVideo }) ?? original else {
                throw MessageFile.Unfit.unreadable
            }
            let type = UTType(shown.uniformTypeIdentifier) ?? .quickTimeMovie
            let copy = URL.temporaryDirectory.appending(path: UUID().uuidString)
                .appendingPathExtension(for: type)
            defer { try? FileManager.default.removeItem(at: copy) }
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: shown, toFile: copy, options: options)
            try Task.checkCancellation()
            // The trimmed one is called the same for every recording.
            let name = ((original ?? shown).originalFilename as NSString).deletingPathExtension
            return try await MessageFile.reading(copy, of: type, named: name)
        }
    }
#endif
