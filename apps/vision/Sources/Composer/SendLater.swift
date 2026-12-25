import SwiftUI

/// Lies behind the page, as `WorkPlace` does, and has the person choose when the
/// message goes out.
struct SendLaterPlace: View {
    let shell: WebShell

    var body: some View {
        @Bindable var composer = shell.composer
        Color.clear.sheet(isPresented: $composer.isScheduling) {
            SendLaterSheet(composer: composer)
        }
    }
}

/// When a message goes out. bb sends it then, whether this device is on or not.
private struct SendLaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let composer: PageComposer
    @State private var now = Date.now
    @State private var chosen: SendTime.Kind? = .minutes(60)
    @State private var own = Date.now
    @State private var isSending = false
    @State private var problem: String?
    @State private var height = 0.0

    var body: some View {
        let times = SendTime.all(from: now)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    message
                    VStack(spacing: 0) {
                        ForEach(times) { row($0) }
                        ownTime
                    }
                    .background(Shade.paper, in: .rect(cornerRadius: 22))
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Shade.alarming)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) { send(times) }
            // Nothing here is typed, and the box's keyboard may still be on its way
            // out. The stack doesn't pass it on from outside.
            .ignoresSafeArea(.keyboard)
            .navigationTitle("Send later")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }.disabled(isSending)
                }
            }
            .background(Shade.ground)
        }
        .interactiveDismissDisabled(isSending)
        #if os(visionOS)
            .frame(width: 520, height: 720)
        #else
            .presentationDetents(height > 0 ? [.height(height + Self.bars)] : [.large])
            .presentationBackground(Shade.ground)
        #endif
        .task {
            // The times go by while this is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                now = .now
            }
        }
    }

    // MARK: - Parts

    private var message: some View {
        let words = (composer.written ?? composer.draft).parts.map { part in
            switch part {
            case .text(let text): text
            case .mention(_, let label): label
            }
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return Text(words.isEmpty ? "What you added" : words)
            .lineLimit(4)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Shade.suggestion, in: .rect(cornerRadius: 22))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 40)
            .accessibilityLabel("Your message: \(words)")
    }

    private func row(_ time: SendTime) -> some View {
        VStack(spacing: 0) {
            Button {
                chosen = time.kind
                problem = nil
            } label: {
                HStack(spacing: 12) {
                    Text(time.title).foregroundStyle(Shade.words)
                    Spacer(minLength: 0)
                    Text(time.date, format: .dateTime.hour().minute())
                        .monospacedDigit()
                        .foregroundStyle(Shade.softWords)
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Shade.link)
                        .opacity(chosen == time.kind ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: rowHeight)
                .contentShape(.rect)
                .lightsUp(in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(chosen == time.kind ? [.isButton, .isSelected] : .isButton)
            Divider().padding(.leading, 16)
        }
    }

    @ViewBuilder
    private var ownTime: some View {
        if chosen == nil {
            DatePicker(
                "Day and time", selection: $own,
                in: now...now.addingTimeInterval(Double(SendTime.latest) * 86400),
                displayedComponents: [.date, .hourAndMinute]
            )
            .onChange(of: own) { problem = nil }
            .padding(.horizontal, 16)
            .frame(minHeight: rowHeight)
        } else {
            Button {
                // Later than any of the others, to begin with.
                own = SendTime.all(from: now).last?.date ?? now
                chosen = nil
                problem = nil
            } label: {
                HStack {
                    Text("Pick a day and time…")
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                }
                .foregroundStyle(Shade.link)
                .padding(.horizontal, 16)
                .frame(minHeight: rowHeight)
                .contentShape(.rect)
                .lightsUp(in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("own-time")
        }
    }

    private func send(_ times: [SendTime]) -> some View {
        // One that has gone by meanwhile isn't among them any more.
        let date = chosen == nil ? own : times.first { $0.kind == chosen }?.date
        return Button {
            guard let date else { return }
            Task { await send(at: date) }
        } label: {
            HStack(spacing: 8) {
                if isSending {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "clock")
                }
                Text(date.map { "Send \(SendTime.words(for: $0, from: now))" } ?? "Pick a time")
                    .monospacedDigit()
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Shade.suggestion, in: .capsule)
            .contentShape(.capsule)
            .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(isSending || date == nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityIdentifier("schedule")
    }

    private func send(at date: Date) async {
        isSending = true
        problem = nil
        // The page only takes whole minutes, and none that has begun.
        let next = max(date, Date.now.addingTimeInterval(60))
        problem = await composer.send(at: next)
        isSending = false
    }

    /// What the title above and the button below take.
    private static let bars = 142.0

    private var rowHeight: Double { max(50, BoxSize.target) }
}
