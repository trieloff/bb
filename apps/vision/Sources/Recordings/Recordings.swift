import SwiftUI

/// What's known of a thread's recordings, for as long as the app has the thread.
@MainActor
@Observable
final class Recordings {
    enum Fault: Equatable {
        case gone
        /// It may come another time.
        case unreachable
        /// The system can't play it.
        case unplayable
        /// One that only comes once somebody asks for it, with how many bytes it has.
        case waits(Int?)
    }

    fileprivate(set) var waves: [String: Wave] = [:]
    fileprivate(set) var faults: [String: Fault] = [:]
    @ObservationIgnored fileprivate var fetches: [String: Task<URL?, Never>] = [:]
}

extension Conversation {
    func piece(_ recording: Recording) -> RecordingPlayer.Piece {
        .init(threadID: threadID, source: recording.source)
    }

    /// Learns how a recording goes: from last time, or else from its file, unless that's large.
    func findWave(of source: String) async {
        guard recordings.waves[source] == nil, [nil, .unreachable].contains(recordings.faults[source]) else { return }
        if let kept = await Stills.wave(stillKey(source)) { return recordings.waves[source] = kept }
        _ = await file(of: source, isAsked: false)
    }

    func play(_ recording: Recording) async {
        let source = recording.source
        let isPlayable = await RecordingPlayer.shared.play(piece(recording)) {
            await file(of: source, isAsked: true)
        }
        if !isPlayable { recordings.faults[source] = .unplayable }
    }

    /// It comes once, however many ask for it, and also if they scroll on meanwhile.
    func file(of source: String, isAsked: Bool) async -> URL? {
        if let running = recordings.fetches[source] {
            let file = await running.value
            if file != nil || !isAsked { return file }
        }
        let fetch = Task { await fetchRecording(source, isAsked) }
        recordings.fetches[source] = fetch
        defer { recordings.fetches[source] = nil }
        return await fetch.value
    }

    private func fetchRecording(_ source: String, _ isAsked: Bool) async -> URL? {
        if isAsked { recordings.faults[source] = nil }
        do {
            let file = try await fetchLarge(source, isAsked: isAsked)
            guard recordings.waves[source] == nil else { return file }
            guard let wave = await Wave.read(file) else {
                recordings.faults[source] = .unplayable
                return nil
            }
            recordings.waves[source] = wave
            recordings.faults[source] = nil
            await Stills.keep(wave, as: stillKey(source))
            return file
        } catch let large as LargeFile.Waits {
            recordings.faults[source] = .waits(large.bytes)
        } catch let failure as ThreadBoard.RequestFailure where (400..<500).contains(failure.status) {
            recordings.faults[source] = .gone
        } catch {
            recordings.faults[source] = .unreachable
        }
        return nil
    }
}

/// A recording to pass on, which is fetched once somebody wants it.
struct RecordingFile: Transferable, Sendable {
    let fetch: @MainActor @Sendable () async -> URL?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .audio) { recording in
            guard let file = await recording.fetch() else { throw CocoaError(.fileNoSuchFile) }
            return SentTransferredFile(file)
        }
    }
}

/// Stops what plays once the person leaves the thread, or talks with bb: that needs the sound.
/// It's a view of its own, for the messages to stay as they are meanwhile.
struct RecordingsRest: View {
    let conversation: Conversation

    var body: some View {
        Color.clear.allowsHitTesting(false)
            .onChange(of: conversation.waits) { _, waits in
                if waits { RecordingPlayer.shared.leave(conversation.threadID) }
            }
            .onChange(of: WebShell.isTalking) { _, isTalking in
                if isTalking { RecordingPlayer.shared.giveWay() }
            }
            .onDisappear { RecordingPlayer.shared.leave(conversation.threadID) }
    }
}
