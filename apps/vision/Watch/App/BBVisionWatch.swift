import SwiftUI

@main
struct BBVisionWatch: App {
    @State private var wrist = Wrist()

    var body: some Scene {
        WindowGroup {
            WristView()
                .environment(wrist.desk)
                .environment(wrist.voice)
                .environment(wrist.line)
                .environment(\.askPhone, .init { wrist.phone.ask() })
                #if DEBUG
                    .modifier(Rehearsed(wrist: wrist))
                #endif
        }
    }
}

/// What the app is made of: the way to the iPhone, the talk, what waits, and what's said.
@MainActor
@Observable
final class Wrist {
    let desk: WristDesk
    let phone: PhoneLine
    let voice = WristVoice()
    let line = OpenLine()

    init(kept: Kept = .shared) {
        desk = WristDesk(kept: kept)
        phone = PhoneLine(kept: kept)
        voice.write = { [desk] in try await desk.writeDown($0) }
        voice.fail = { [desk] in desk.failure = $0 }
        desk.onAnswer = { [line] in line.answered($0, $1, isUndone: $2) }
        line.cues.onRing = { Feeling.heard.play() }
        line.onAnswer = { [desk] in Task { await desk.refresh() } }
        desk.onLost = { [phone] in phone.ask() }
        phone.onChange = { [weak self] in self?.connect() }
        connect()
        phone.open()
    }

    func connect() {
        desk.attach(try? ServerLink.current())
        Task { await desk.refresh() }
    }
}

/// Asks the iPhone once more for the way in.
struct AskPhone {
    var ask: @MainActor () -> Void = {}
    @MainActor func callAsFunction() { ask() }
}

extension EnvironmentValues {
    @Entry var askPhone = AskPhone()
}
