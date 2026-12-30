import SwiftUI

/// The person's own words. A tap opens a screen that listens; whoever holds it down
/// is done once they let go. The keyboard is for where nobody can speak.
struct SayLink: View {
    @Environment(WristVoice.self) private var voice
    @Environment(OpenLine.self) private var line
    let name: String
    var title = "Say it"
    var symbol = "microphone.fill"
    var isMain = false
    let say: @MainActor (String) -> Void

    @State private var id = UUID().uuidString
    @State private var holding: Task<Void, Never>?
    /// The button is also tapped when the finger goes up.
    @State private var wasHeld = false

    private static let hold = Duration.milliseconds(350)

    var body: some View {
        let isHeld = voice.talk?.id == id && voice.talk?.isHeld == true
        HStack(spacing: 6) {
            Button {
                if !wasHeld { begin(isHeld: false) }
            } label: {
                // Its shape stays as it is: the system ends the touch on a button that
                // becomes another.
                WristLabel(title: title, symbol: symbol)
                    .opacity(isHeld ? 0 : 1)
                    .overlay { if isHeld { Listening(height: 28, bars: 13) } }
            }
            .buttonStyle(HoldStyle(isMain: isMain || isHeld, press: press))
            // The talk has the microphone.
            .disabled(line.isLive)
            .accessibilityHint("To \(name)")
            .accessibilityIdentifier("say")
            WriteLink(name: name, write: say).wristButton().frame(width: 48)
                .opacity(isHeld ? 0 : 1).disabled(isHeld)
        }
    }

    private func press(_ isDown: Bool) {
        holding?.cancel()
        if isDown {
            wasHeld = false
            holding = Task {
                try? await Task.sleep(for: Self.hold)
                guard !Task.isCancelled else { return }
                wasHeld = true
                begin(isHeld: true)
            }
        } else if wasHeld {
            Task { await voice.finish() }
        }
    }

    private func begin(isHeld: Bool) {
        Task { await voice.begin(.init(id: id, name: name, isHeld: isHeld, take: say)) }
    }
}

/// Looks like the system's, and says when the finger is down. A gesture of its own
/// would keep the finger from scrolling.
private struct HoldStyle: ButtonStyle {
    @Environment(\.accents) private var accents
    let isMain: Bool
    let press: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 8.5)
            .foregroundStyle(.white)
            .background(
                isMain ? AnyShapeStyle((accents?.suggestion ?? .suggestion).dark) : AnyShapeStyle(Color(white: 0.25)),
                in: .rect(cornerRadius: 22))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect(cornerRadius: 22))
            .onChange(of: configuration.isPressed) { press(configuration.isPressed) }
    }
}

/// Opens the system's keyboard, scribble and dictation. It says there whom the words
/// go to.
struct WriteLink: View {
    let name: String
    let write: @MainActor (String) -> Void

    var body: some View {
        TextFieldLink(prompt: Text("To \(name)")) {
            Image(systemName: "keyboard").wristFont(.body).frame(minHeight: 28)
        } onSubmit: { words in
            write(words)
        }
        .accessibilityLabel("Write")
        .accessibilityHint("To \(name)")
        .accessibilityIdentifier("write")
    }
}

/// How loud it is, and whether bb still writes it down.
private struct Listening: View {
    @Environment(WristVoice.self) private var voice
    @Environment(\.accessibilityReduceMotion) private var isStill
    let height: Double
    var bars = WristVoice.bars

    var body: some View {
        Group {
            if voice.stage == .writing {
                ProgressView()
            } else if isStill {
                Image(systemName: "waveform", variableValue: min(1, 0.2 + (voice.levels.last ?? 0) * 2))
                    .font(.system(size: height * 0.7))
            } else {
                HStack(spacing: 3) {
                    ForEach(0..<bars, id: \.self) { place in
                        let missing = bars - voice.levels.count
                        let level = place < missing ? 0 : voice.levels[place - missing]
                        // Speech lies low between silence and as loud as can be.
                        Capsule().frame(width: 3, height: max(3, height * min(1, sqrt(level) * 1.3)))
                    }
                }
                .animation(.linear(duration: 0.1), value: voice.levels)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voice.stage == .writing ? "Writing it down" : "Listening")
    }
}

/// All there is while the person speaks: to whom, and the button that ends it.
struct ListeningPage: View {
    @Environment(WristVoice.self) private var voice
    @Environment(\.accessibilityReduceMotion) private var isStill
    let name: String

    var body: some View {
        let level = isStill ? 0.7 : 0.35 + 0.65 * min(1, sqrt(voice.levels.last ?? 0) * 1.3)
        VStack(spacing: 4) {
            Text("To \(name)").wristFont(.title).lineLimit(1).scenePadding(.horizontal)
            Pulse(level: voice.stage == .writing ? 0.3 : level, shade: Shade(.white.opacity(0.8)))
                .animation(isStill ? nil : .easeOut(duration: 0.15), value: level)
                .overlay {
                    if voice.stage == .writing {
                        ProgressView()
                    } else {
                        Image(systemName: "microphone.fill").font(.title3)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(voice.stage == .writing ? "Writing it down" : "Listening")
                .accessibilityIdentifier("listening")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 12)
        .foregroundStyle(Shade.words)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", systemImage: "xmark") { voice.cancel() }
                    .accessibilityIdentifier("cancel-voice")
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button {
                    Task { await voice.finish() }
                } label: {
                    Image(systemName: "arrow.up")
                }
                .mainBarButton()
                .handGestureShortcut(.primaryAction)
                .disabled(voice.stage == .writing)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("send-voice")
                Spacer()
            }
        }
    }
}
