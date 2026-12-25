import SwiftUI

/// Takes the box's place while the page records.
struct RecordingBar: View {
    let composer: PageComposer
    let voice: PageComposer.Voice
    @State private var start = Date.now

    var body: some View {
        HStack(spacing: 0) {
            button("Cancel recording", "xmark", Shade.softWords) {
                composer.press(voice.cancel)
            }
            if voice.isTranscribing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Transcribing…").font(.subheadline).foregroundStyle(Shade.softWords)
                }
                .frame(maxWidth: .infinity)
            } else {
                Waveform(levels: composer.levels)
                    .foregroundStyle(Shade.link)
                    .frame(maxWidth: .infinity, maxHeight: 28)
                    .accessibilityHidden(true)
                Text(start, style: .timer)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .padding(.leading, 10)
                    .accessibilityLabel("Recording")
                button("Stop and add to draft", "checkmark", Shade.words) {
                    composer.press(voice.insert)
                }
                Button {
                    composer.press(voice.send)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: BoxSize.disc * 0.47, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: BoxSize.disc, height: BoxSize.disc)
                        .background(Shade.suggestion, in: .circle)
                        .lightsUp(in: .circle)
                        .frame(width: BoxSize.target, height: BoxSize.target)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send voice input")
            }
        }
        .padding(.horizontal, 3)
        .onAppear { UIAccessibility.post(notification: .announcement, argument: "Recording") }
    }

    private func button(
        _ title: String, _ symbol: String, _ shade: Shade, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: BoxSize.icon * 0.9, weight: .semibold))
                .foregroundStyle(shade)
                .frame(width: BoxSize.target, height: BoxSize.target)
                .contentShape(.rect)
                .lightsUp(in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private struct Waveform: View {
    let levels: [Double]

    var body: some View {
        Canvas { context, size in
            let step = 5.0
            let count = Int(size.width / step)
            for (index, level) in levels.suffix(count).reversed().enumerated() {
                let height = max(3, size.height * min(1, level * 2.5))
                let bar = CGRect(
                    x: size.width - Double(index + 1) * step, y: (size.height - height) / 2,
                    width: 3, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .foreground)
            }
        }
    }
}
