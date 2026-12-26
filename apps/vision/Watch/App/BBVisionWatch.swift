import SwiftUI

@main
struct BBVisionWatch: App {
    @State private var wrist = Wrist()

    var body: some Scene {
        WindowGroup {
            WristView()
                .environment(wrist.desk)
                .environment(\.askPhone, .init { wrist.phone.ask() })
                #if DEBUG
                    .modifier(Rehearsed(wrist: wrist))
                #endif
        }
    }
}

/// What the app is made of: the way to the iPhone, and what waits.
@MainActor
@Observable
final class Wrist {
    let desk: WristDesk
    let phone: PhoneLine

    init(kept: Kept = .shared) {
        desk = WristDesk(kept: kept)
        phone = PhoneLine(kept: kept)
        desk.onLost = { [phone] in phone.ask() }
        phone.onChange = { [weak self] in self?.connect() }
        connect()
        phone.open()
    }

    func connect() { desk.attach(try? ServerLink.current()) }
}

/// Asks the iPhone once more for the way in.
struct AskPhone {
    var ask: @MainActor () -> Void = {}
    @MainActor func callAsFunction() { ask() }
}

extension EnvironmentValues {
    @Entry var askPhone = AskPhone()
}
