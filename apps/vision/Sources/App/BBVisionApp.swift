import SwiftUI

enum WindowID {
    static let main = "main"
    static let thread = "thread"
    static let eye = "eye"
    static let design = "design"
    static let talk = "talk"
    /// The room, for the orb of a talk.
    static let orb = "orb"
}

@main
struct BBVisionApp: App {
    @State private var model: AppModel

    init() {
        WebCache.keepNothing()
        NewThreadChoices.move()
        _model = State(initialValue: AppModel())
        #if os(iOS)
            WatchHandover.shared.start()
        #endif
        PushTokens.shared.start()
        #if DEBUG && targetEnvironment(macCatalyst)
            FirstLook.begin()
        #endif
    }

    var body: some Scene {
        #if os(visionOS)
            RoomScenes(model: model)
        #else
            HandheldScenes(model: model)
        #endif
    }
}
