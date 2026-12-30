import AVKit
import SwiftUI

/// A film or a model as large as the window, or what there is in its place meanwhile.
struct MovingPage: View {
    enum State: Equatable {
        case loading, missing
        /// Too much to come by itself, with how many bytes it has.
        case waits(Int?)
    }

    let showing: Showing
    let file: URL?
    let state: State
    let isInFront: Bool
    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }
    var load: () -> Void = {}

    var body: some View {
        if let file {
            switch showing {
            case .film: FilmPage(file: file, isInFront: isInFront)
            default: ModelPage(file: file, isInFront: isInFront, onTap: onTap, onZoom: onZoom)
            }
        } else {
            switch state {
            case .loading: ProgressView().accessibilityLabel("Loading")
            case .missing: MediaNote(showing: showing, words: "Unavailable")
            case .waits(let bytes):
                Button(action: load) {
                    ShowingSign(showing: showing, bytes: bytes, hasStill: false)
                        .frame(width: 180, height: 140)
                        .background(Shade.hollow, in: GalleryCard.shape)
                        .contentShape(GalleryCard.shape)
                        .lightsUp(in: GalleryCard.shape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Load")
                .accessibilityIdentifier("load-large")
            }
        }
    }
}

/// A film as large as the window, with the system's controls. It plays while it's in front, and
/// never more than one does.
struct FilmPage: View {
    let file: URL
    let isInFront: Bool
    @State private var reel = Reel()
    /// Whether somebody talked with bb since it opened. It stays silent, then.
    @State private var isSilent = false

    private struct Need: Equatable {
        let isInFront, isSilent: Bool
    }

    var body: some View {
        ZStack {
            if reel.hasFailed {
                MediaNote(showing: .film, words: "Can’t be played")
            } else if isInFront {
                Screen(player: reel.player)
            }
        }
        .onChange(of: WebShell.isTalking, initial: true) { _, isTalking in if isTalking { isSilent = true } }
        .task(id: Need(isInFront: isInFront, isSilent: isSilent || WebShell.isTalking)) {
            guard isInFront else { return reel.stop() }
            await reel.play(file, isSilent: isSilent || WebShell.isTalking)
        }
        .onDisappear { reel.stop() }
    }

    private struct Screen: UIViewControllerRepresentable {
        let player: AVPlayer

        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let screen = AVPlayerViewController()
            screen.player = player
            screen.view.backgroundColor = .clear
            screen.updatesNowPlayingInfoCenter = false
            #if !os(visionOS)
                screen.allowsPictureInPicturePlayback = false
            #endif
            return screen
        }

        func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {}

        static func dismantleUIViewController(_ screen: AVPlayerViewController, coordinator: ()) {
            screen.player?.pause()
            screen.player = nil
        }
    }
}

/// Plays one film, and has any other stop.
@MainActor
@Observable
final class Reel {
    let player = AVPlayer()
    private(set) var hasFailed = false
    @ObservationIgnored private var tookSound = false
    private static weak var current: Reel?

    func play(_ file: URL, isSilent: Bool) async {
        stop()
        guard let item = await Self.item(of: file, isSilent: isSilent) else {
            hasFailed = !Task.isCancelled
            return
        }
        guard !Task.isCancelled else { return }
        Self.current?.stop()
        Self.current = self
        hasFailed = false
        if !isSilent { takeSound() }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        if Self.current === self { Self.current = nil }
        guard tookSound else { return }
        tookSound = false
        let audio = AVAudioSession.sharedInstance()
        guard audio.category == .playback else { return }
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        try? audio.setCategory(.soloAmbient)
    }

    /// It's heard with the phone set to silent, too, as somebody asked for it. What listens to the
    /// person keeps the sound as it has it.
    private func takeSound() {
        let audio = AVAudioSession.sharedInstance()
        guard audio.category != .playAndRecord else { return }
        try? audio.setCategory(.playback, mode: .moviePlayback)
        tookSound = true
    }

    /// Nil for one the system can't play. During a talk it has no sound at all: even one that's
    /// muted would take it from the talk.
    static func item(of file: URL, isSilent: Bool) async -> AVPlayerItem? {
        let asset = AVURLAsset(url: file)
        guard (try? await asset.load(.isPlayable)) == true else { return nil }
        guard isSilent else { return AVPlayerItem(asset: asset) }
        let silent = AVMutableComposition()
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
            let (range, turn) = try? await track.load(.timeRange, .preferredTransform),
            let copy = silent.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { return nil }
        try? copy.insertTimeRange(range, of: track, at: .zero)
        copy.preferredTransform = turn
        return AVPlayerItem(asset: silent)
    }
}
