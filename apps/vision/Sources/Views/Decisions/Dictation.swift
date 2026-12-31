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
        SoundTurn.clear()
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
            let data = try await ThreadBoard.send(Self.request(sound), session)
            return try JSONDecoder().decode(VoiceForm.Answer.self, from: data).text.trimmed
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
        let form = VoiceForm(sound, boundary: boundary)
        return .init(
            method: "POST", path: VoiceForm.path, body: form.body, bodyType: form.type)
    }
}

/// Where the person answers in their own words, written or spoken.
struct WordsField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isInPanel) private var isInPanel
    @Environment(\.isInBar) private var isInBar
    @Environment(\.fieldPage) private var page
    let prompt: String
    @Binding var text: String
    var isWriting: FocusState<Bool>.Binding
    /// Whether there's something to send without words.
    var canBeEmpty = false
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
            .modifier(FieldGround(isInBar: isInBar, shade: isInPanel ? .hollow : .paper))
            if let failure = dictation.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
            }
        }
        .id(FieldPlace.field)
        // The system only scrolls to a field when it gets the keyboard, not as it grows.
        .onGeometryChange(for: Double.self) { $0.size.height } action: { _ in
            guard isWriting.wrappedValue, let page else { return }
            // Once the page has the field's new height.
            Task { page.scrollTo(FieldPlace.field, anchor: .bottom) }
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
        case .idle where (text.trimmed != nil || canBeEmpty) && send != nil:
            Button("Send", systemImage: "arrow.up") { send?() }
                .buttonStyle(RoundButtonStyle(isMain: true, ground: .clear))
                .keyboardShortcut(isWriting.wrappedValue ? .init(.return, modifiers: .command) : nil)
                .accessibilityIdentifier("send-reply")
        case .idle:
            Button("Dictate", systemImage: "microphone") { Task { await dictation.start() } }
                .buttonStyle(RoundButtonStyle(ground: .clear))
        }
    }
}

/// Glass over a page, and otherwise a part of it.
private struct FieldGround: ViewModifier {
    let isInBar: Bool
    let shade: Shade

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: InboxSize.target / 2, style: .continuous)
        if isInBar { content.floats(in: shape) } else { content.background(shade, in: shape) }
    }
}

private enum FieldPlace { case field }

extension EnvironmentValues {
    /// Whether the field and what's beside it float over the page.
    @Entry var isInBar = false
    /// The scroll view the field for words is in.
    @Entry fileprivate var fieldPage: ScrollViewProxy?
}

extension View {
    /// Has a scroll view follow the field for words in it as that grows.
    func keepsFieldInView() -> some View {
        ScrollViewReader { page in environment(\.fieldPage, page) }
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
            .font(.body.bold())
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
