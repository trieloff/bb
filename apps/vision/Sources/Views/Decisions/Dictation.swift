import SwiftUI

/// Writes down what the person says, with the service bb is set up to use, as
/// the message box does.
@MainActor
@Observable
final class Dictation {
    enum State: Equatable { case idle, recording, writing }

    private(set) var state = State.idle
    /// How loud it is, from 0 to 1.
    private(set) var level = 0.0
    var failure: String?

    @ObservationIgnored private let recorder = VoiceRecorder()
    @ObservationIgnored private var isLeft = false

    func start() async {
        guard state == .idle else { return }
        failure = nil
        isLeft = false
        state = .recording
        do {
            try await recorder.start { [weak self] in self?.level = $0 }
            // The person may have gone on while the system asked them.
            if isLeft { cancel() }
        } catch {
            state = .idle
            failure = error.localizedDescription
        }
    }

    /// What was said; nil if that can't be had.
    func finish(with session: ServerSession?) async -> String? {
        guard state == .recording, let session else { return nil }
        state = .writing
        defer { state = .idle }
        do {
            guard let sound = Data(base64Encoded: try recorder.stop()) else { return nil }
            struct Answer: Decodable { let text: String }
            let data = try await ThreadBoard.send(Self.request(sound), session)
            return try JSONDecoder().decode(Answer.self, from: data).text.trimmed
        } catch {
            failure = error.localizedDescription
            return nil
        }
    }

    func cancel() {
        isLeft = true
        recorder.discard()
        if state == .recording { state = .idle }
    }

    nonisolated static func request(
        _ sound: Data, boundary: String = UUID().uuidString
    ) -> ThreadBoard.Request {
        var body = Data(
            """
            --\(boundary)\r
            Content-Disposition: form-data; name="file"; filename="voice.m4a"\r
            Content-Type: audio/mp4\r
            \r

            """.utf8)
        body.append(sound)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return .init(
            method: "POST", path: "system/voice-transcription", body: body,
            bodyType: "multipart/form-data; boundary=\(boundary)")
    }
}

/// Where the person answers in their own words, written or spoken.
struct WordsField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isInPanel) private var isInPanel
    let prompt: String
    @Binding var text: String
    var isWriting: FocusState<Bool>.Binding
    /// What the button at its end does; without one the words only stay.
    var send: (() -> Void)?
    @State private var dictation = Dictation()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 0) {
                if dictation.state == .idle {
                    TextField(prompt, text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .focused(isWriting)
                        .padding(.vertical, 8)
                        .frame(minHeight: InboxSize.target)
                        .accessibilityIdentifier("reply")
                } else {
                    listening
                }
                button
            }
            .padding(.leading, 16)
            .background(
                isInPanel ? .hollow : Shade.paper, in: .rect(cornerRadius: InboxSize.target / 2))
            if let failure = dictation.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
            }
        }
        .onDisappear { dictation.cancel() }
    }

    private var listening: some View {
        HStack(spacing: 8) {
            if dictation.state == .writing {
                ProgressView()
                Text("Writing it down…")
            } else {
                Image(systemName: "waveform", variableValue: min(1, 0.2 + dictation.level * 2))
                    .foregroundStyle(Shade.link)
                Text("Listening…")
            }
            Spacer(minLength: 0)
            if dictation.state == .recording {
                Button("Cancel", action: dictation.cancel)
                    .buttonStyle(RoomyButtonStyle(height: InboxSize.target))
                    .foregroundStyle(Shade.link)
            }
        }
        .foregroundStyle(Shade.softWords)
        .frame(minHeight: InboxSize.target)
    }

    @ViewBuilder
    private var button: some View {
        switch dictation.state {
        case .writing: EmptyView()
        case .recording:
            Button("Stop and write it down", systemImage: "checkmark") {
                Task {
                    guard let words = await dictation.finish(with: model.board.session) else { return }
                    text = [text.trimmed, words].compactMap(\.self).joined(separator: " ")
                }
            }
            .buttonStyle(RoundButtonStyle(isMain: true, ground: .clear))
        case .idle where text.trimmed != nil && send != nil:
            Button("Send", systemImage: "arrow.up") { send?() }
                .buttonStyle(RoundButtonStyle(isMain: true, ground: .clear))
                .keyboardShortcut(isWriting.wrappedValue ? .init(.return, modifiers: .command) : nil)
                .accessibilityIdentifier("send-reply")
        case .idle:
            Button("Dictate", systemImage: "mic") { Task { await dictation.start() } }
                .buttonStyle(RoundButtonStyle(ground: .clear))
        }
    }
}

/// A sign in a circle, as large as a finger or a look needs.
struct RoundButtonStyle: ButtonStyle {
    @Environment(\.isInPanel) private var isInPanel
    var isMain = false
    var ground: Shade?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .foregroundStyle(isMain ? Shade(.white) : .link)
            .frame(width: InboxSize.target, height: InboxSize.target)
            .background {
                Circle().fill(isMain ? .suggestion : ground ?? (isInPanel ? .hollow : .paper)).padding(isMain ? 5 : 0)
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.circle)
            .lightsUp(in: .circle)
    }
}

extension Shade { static let clear = Shade(.clear) }
