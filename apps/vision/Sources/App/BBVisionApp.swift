import SwiftUI

enum WindowID {
    static let main = "main"
    static let thread = "thread"
    static let agents = "agents"
}

@main
struct BBVisionApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        #if os(visionOS)
            RoomScenes(model: model)
        #else
            HandheldScenes(model: model)
        #endif
    }
}
