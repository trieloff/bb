import Observation
import SwiftUI

/// Has the talk's orb in the room or in a volume beside other apps, and brings it from one to
/// the other. The talk itself is the page's and goes on through all of it.
@MainActor
@Observable
final class OrbHost {
    /// How the two open and close. Only views can do that; these are of the window the talk is in,
    /// as the orb's own may be gone by then.
    @MainActor
    struct Doors {
        let openSpace: OpenImmersiveSpaceAction
        let closeSpace: DismissImmersiveSpaceAction
        let openWindow: OpenWindowAction
        let closeWindow: DismissWindowAction

        fileprivate func open(_ home: OrbHome) async -> Bool {
            switch home {
            case .room:
                guard case .opened = await openSpace(id: WindowID.orb) else { return false }
            case .volume:
                openWindow(id: WindowID.talk, value: RoomKey.only)
            }
            return true
        }

        fileprivate func close(_ home: OrbHome) async {
            switch home {
            case .room: await closeSpace()
            case .volume: closeWindow(id: WindowID.talk, value: RoomKey.only)
            }
        }
    }

    /// The page whose talk it is.
    private(set) weak var shell: WebShell?
    private(set) var housing: OrbHousing
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private var doors: Doors?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// How many times it went somewhere, to know the last.
    @ObservationIgnored private var moves = 0
    @ObservationIgnored private var ending: Task<Void, Never>?
    /// The next orb. It takes a moment to make, in which the room opens.
    @ObservationIgnored private var figure: Task<OrbFigure, any Error>?
    private static let key = "orbHome"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        housing = OrbHousing(last: defaults.string(forKey: Self.key).flatMap(OrbHome.init) ?? .room)
    }

    /// One for whoever shows it. It can't be in two places.
    func takeFigure() async throws -> OrbFigure {
        prepare()
        guard let taken = figure else { throw CancellationError() }
        figure = nil
        // Another one for when it goes elsewhere, which the system may want at any time.
        Task {
            try? await Task.sleep(for: .seconds(3))
            if housing.now != nil { prepare() }
        }
        return try await taken.value
    }

    func prepare() { figure = figure ?? Task { try await OrbFigure() } }

    /// The talk has all of its view, which is the orb.
    func begin(_ shell: WebShell, with doors: Doors) {
        ending?.cancel()
        (self.shell, self.doors) = (shell, doors)
        guard housing.now == nil else { return }
        housing.begin()
        follow(from: nil)
    }

    func move(to home: OrbHome) {
        let before = housing.now
        housing.move(to: home)
        follow(from: before)
    }

    /// The system closed the room, or never opened it.
    func isWithoutRoom() {
        // While it opens, that says so itself.
        guard housing.now == .room, opening == nil else { return }
        housing.losesRoom()
        follow(from: nil)
    }

    /// Closed from its own bar. The talk goes on, in its small bar.
    func isWithoutVolume() {
        guard housing.now == .volume, opening == nil else { return }
        shell?.talk.isFull = false
        end()
    }

    /// The talk has its small bar again, or is over. The orb goes home first, and says when it's
    /// there; without a word from it, it's gone all the same.
    func leave() {
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { self?.end() }
        }
    }

    func end() {
        ending?.cancel()
        guard let home = housing.now else { return }
        housing.end()
        follow(from: home)
    }

    /// The page went, and its talk with it.
    func forget(_ id: ObjectIdentifier?) {
        guard let shell, ObjectIdentifier(shell) == id else { return }
        self.shell = nil
        end()
    }

    /// One after the other, as the system opens one space at a time.
    private func follow(from before: OrbHome?) {
        defaults.set(housing.last.rawValue, forKey: Self.key)
        let last = opening
        moves += 1
        if housing.now != nil { prepare() }
        let move = moves
        opening = Task {
            await last?.value
            // It may have been moved on meanwhile.
            if let now = housing.now, now != before, let doors, await !doors.open(now) {
                housing.isRefused()
                if housing.now == .volume { _ = await doors.open(.volume) }
            }
            if let before, before != housing.now { await doors?.close(before) }
            if move == moves { opening = nil }
        }
    }
}
