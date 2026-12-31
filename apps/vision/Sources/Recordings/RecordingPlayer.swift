import AVFoundation
import UIKit

/// Plays one recording at a time. It isn't part of any view, as those are let go of while one
/// scrolls.
@MainActor
@Observable
final class RecordingPlayer: Heard {
    struct Piece: Hashable {
        let threadID: String
        /// What of the thread's card it's on; nil for one in a message.
        var itemID: String?
        let source: String
    }

    static let shared = RecordingPlayer()

    private(set) var playing: Piece?
    /// The one that plays as soon as it's here.
    private(set) var awaited: Piece?
    /// Where those that were stopped go on.
    private var places: [Piece: Double] = [:]
    /// Where the one that plays was set to last. For a moment the system may still say less.
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let end = End()
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init() {
        end.action = { [weak self] in self?.hasEnded($0) }
        func pause(on name: Notification.Name, if isMeant: @escaping @Sendable (Notification) -> Bool = { _ in true }) {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] news in
                    guard isMeant(news) else { return }
                    MainActor.assumeIsolated { self?.giveWay() }
                })
        }
        pause(on: UIApplication.didEnterBackgroundNotification)
        // A call comes in, or the headphones come off.
        pause(on: AVAudioSession.interruptionNotification) {
            $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
        }
        pause(on: AVAudioSession.routeChangeNotification) {
            $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        }
    }

    isolated deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// How far it is, in seconds.
    func time(of piece: Piece) -> Double {
        if piece == playing, let player { return max(start, player.currentTime) }
        return places[piece] ?? 0
    }

    /// Goes on where it was. What plays meanwhile does so until this one is here.
    /// - Returns: false if the system can't play it.
    @discardableResult
    func play(_ piece: Piece, from file: () async -> URL?) async -> Bool {
        awaited = piece
        let file = await file()
        guard awaited == piece else { return true }
        guard let file else {
            awaited = nil
            return true
        }
        let next = await Self.open(file)
        guard awaited == piece else { return true }
        awaited = nil
        guard let next else { return false }
        pause()
        SoundTurn.take(for: self, .default)
        #if targetEnvironment(simulator)
            // Whoever sits at the Mac would hear it.
            next.volume = 0
        #endif
        let place = places[piece] ?? 0
        start = place < next.duration - 0.1 ? place : 0
        next.currentTime = start
        next.delegate = end
        guard next.play() else {
            SoundTurn.leave(self)
            return false
        }
        (player, playing) = (next, piece)
        return true
    }

    func pause() {
        guard let playing else { return }
        places[playing] = time(of: playing)
        rest()
    }

    func giveWay() {
        awaited = nil
        pause()
    }

    func go(to time: Double, in piece: Piece) {
        let time = max(0, time)
        if piece == playing, let player {
            start = min(time, max(0, player.duration - 0.05))
            player.currentTime = start
        } else {
            places[piece] = time
        }
    }

    /// The person left the thread, or answered or left just one thing on its card. Whoever comes
    /// back starts anew.
    func leave(_ threadID: String, itemID: String? = nil) {
        func isLeft(_ piece: Piece) -> Bool {
            piece.threadID == threadID && (itemID == nil || piece.itemID == itemID)
        }
        if awaited.map(isLeft) == true { awaited = nil }
        if playing.map(isLeft) == true { rest() }
        places = places.filter { !isLeft($0.key) }
    }

    private func hasEnded(_ ended: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == ended else { return }
        if let playing { places[playing] = nil }
        rest()
    }

    private func rest() {
        player?.stop()
        (player, playing) = (nil, nil)
        SoundTurn.leave(self)
    }

    /// It may have to look through a file for how long it is.
    @concurrent
    private static func open(_ file: URL) async -> sending AVAudioPlayer? {
        guard let player = try? AVAudioPlayer(contentsOf: file), player.prepareToPlay() else { return nil }
        return player
    }

    private final class End: NSObject, AVAudioPlayerDelegate {
        @MainActor var action: (ObjectIdentifier) -> Void = { _ in }

        nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully isWhole: Bool) {
            let ended = ObjectIdentifier(player)
            Task { @MainActor in action(ended) }
        }
    }
}
