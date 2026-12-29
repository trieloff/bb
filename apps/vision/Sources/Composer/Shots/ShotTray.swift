import SwiftUI

/// The latest screenshots over the message box, for as long as the person chooses from
/// them. It has nothing and looks at nothing unless they've switched it on.
@MainActor
@Observable
final class ShotTray {
    /// Why it didn't open, for its entry in the menu.
    enum Lack: Equatable {
        case none, closed

        var words: String {
            switch self {
            case .none: "None yet"
            case .closed: "No access"
            }
        }
    }

    private(set) var isOpen = false
    /// Whether the box shows what's attached once the tray is closed. A row that came with the
    /// first one chosen would move the tray from under the finger.
    fileprivate(set) var hidesAttached = false
    private(set) var lack: Lack?
    /// Where a Mac keeps them. Elsewhere the system shows them itself.
    let folder: ShotFolder?
    /// Where the server keeps those that were chosen.
    var arrived: [String: String] = [:]
    /// Those on their way, which the next one goes after.
    @ObservationIgnored var arriving: Task<Void, Never>?
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private(set) var openings = 0

    init(folder: ShotFolder?, settings: UserDefaults = .standard) {
        (self.folder, self.settings) = (folder, settings)
    }

    convenience init() {
        #if targetEnvironment(macCatalyst)
            self.init(folder: ShotFolder())
        #else
            self.init(folder: nil)
        #endif
    }

    /// Whether the plus button shows it, on this device.
    var isOn: Bool {
        get { settings.bool(forKey: Preference.screenshots) }
        set {
            settings.set(newValue, forKey: Preference.screenshots)
            lack = nil
            if !newValue { close() }
        }
    }

    /// Answers whether there's anything to see.
    @discardableResult
    func open() async -> Bool {
        guard isOn else { return false }
        openings += 1
        let opening = openings
        if let folder {
            do {
                try await folder.open()
                guard opening == openings else { return isOpen }
                lack = folder.shots.isEmpty ? Lack.none : nil
            } catch {
                guard opening == openings else { return isOpen }
                lack = .closed
            }
            guard lack == nil else {
                folder.close()
                return false
            }
        }
        isOpen = true
        return true
    }

    func close() {
        openings += 1
        folder?.close()
        if isOpen { isOpen = false }
    }
}

extension Composer {
    @discardableResult
    func openTray() async -> Bool {
        tray.hidesAttached = attachments.isEmpty && uploads.isEmpty
        return await tray.open()
    }

    /// Opens the tray, or with a second tap the menu in its place, which would cover it above a
    /// phone's keyboard. If there's nothing to see, there's only the menu, until there is.
    func tapPlus(openingMenu open: @escaping () -> Void) {
        guard tray.isOn, !tray.isOpen else {
            tray.close()
            return open()
        }
        Task { if await !openTray(), tray.lack != nil { open() } }
    }

    /// Those of the tray that go along with the message.
    var chosenShots: Set<String> {
        let paths = Set(attachments.map(\.path))
        return Set(tray.arrived.filter { paths.contains($0.value) }.keys)
            .union(uploads.compactMap(\.shot))
    }

    /// Takes one out of the message again.
    func putBack(shot: String) {
        uploads.filter { $0.shot == shot }.forEach(remove)
        for attachment in attachments where attachment.path == tray.arrived[shot] { remove(attachment) }
    }

    func choose(_ shot: ShotFile, in folder: ShotFolder) {
        if chosenShots.contains(shot.id) {
            putBack(shot: shot.id)
        } else {
            attach(shot.url.lastPathComponent, shot: shot.id, reading: folder.reader(of: shot))
        }
    }

    /// Follows what's chosen in the system's own view of them, which tells all of it each time.
    func follow(shots: [(id: String, provider: NSItemProvider)]) {
        let chosen = chosenShots
        for shot in chosen.subtracting(shots.map(\.id)) { putBack(shot: shot) }
        for shot in shots where !chosen.contains(shot.id) { attach([shot.provider], shot: shot.id) }
    }
}
