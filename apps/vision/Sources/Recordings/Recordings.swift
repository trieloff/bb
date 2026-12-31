import SwiftUI

/// What's known of a thread's recordings for as long as the app has the thread, or of those on cards.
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

/// What has recordings: a thread, or something on a decision card.
@MainActor
protocol RecordingSource {
    var recordings: Recordings { get }
    func piece(_ recording: Recording) -> RecordingPlayer.Piece
    /// Under what the device keeps how one goes.
    func stillKey(_ source: String) -> Stills.Key
    /// Its file. Without being asked for, a large one doesn't come.
    func fetchLarge(_ source: String, isAsked: Bool) async throws -> URL
}

extension Conversation: RecordingSource {
    func piece(_ recording: Recording) -> RecordingPlayer.Piece {
        .init(threadID: threadID, source: recording.source)
    }
}

extension RecordingSource {
    /// Learns how a recording goes: from last time, or else from its file, unless that's large.
    func findWave(of source: String) async {
        guard recordings.waves[source] == nil, [nil, .unreachable].contains(recordings.faults[source]) else { return }
        if let kept = await Stills.wave(stillKey(source)) { return recordings.waves[source] = kept }
        _ = await recording(source, isAsked: false)
    }

    func play(_ recording: Recording) async {
        let source = recording.source
        let isPlayable = await RecordingPlayer.shared.play(piece(recording)) {
            await self.recording(source, isAsked: true)
        }
        if !isPlayable { recordings.faults[source] = .unplayable }
    }

    /// Its file. It comes once, however many ask for it, and also if they scroll on meanwhile.
    func recording(_ source: String, isAsked: Bool) async -> URL? {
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

extension View {
    /// The same for what's on a thread's card: they stop once the person goes on to another card,
    /// or leaves this one.
    /// - Parameter posted: when the card came, as the next one has the same ids for its items.
    func restsRecordings(of items: Set<String>, in threadID: String, posted: Date) -> some View {
        modifier(CardRecordingsRest(card: .init(items: items, threadID: threadID, posted: posted)))
    }

    func restsRecordings(of entry: Attention.Entry) -> some View {
        let item: String? = if case .card(let id) = entry.source { id } else { nil }
        return restsRecordings(of: item.map { [$0] } ?? [], in: entry.threadID, posted: entry.since)
    }
}

private struct CardRecordingsRest: ViewModifier {
    struct Card: Equatable {
        let items: Set<String>
        let threadID: String
        let posted: Date
    }

    let card: Card

    func body(content: Content) -> some View {
        content
            .onChange(of: card) { before, card in
                let isSame = before.threadID == card.threadID && before.posted == card.posted
                leave(isSame ? before.items.subtracting(card.items) : before.items, of: before)
            }
            .onChange(of: WebShell.isTalking) { _, isTalking in
                if isTalking { RecordingPlayer.shared.giveWay() }
            }
            .onDisappear { leave(card.items, of: card) }
    }

    private func leave(_ items: Set<String>, of card: Card) {
        for item in items { RecordingPlayer.shared.leave(card.threadID, itemID: item) }
    }
}
