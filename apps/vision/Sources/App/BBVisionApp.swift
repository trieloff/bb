import SwiftUI

enum WindowID {
    static let main = "main"
    static let thread = "thread"
    static let overview = "overview"
}

@main
struct BBVisionApp: App {
    @State private var model = AppModel()

    #if os(iOS)
        init() { WatchHandover.shared.start() }
    #endif

    var body: some Scene {
        #if os(visionOS)
            RoomScenes(model: model)
        #else
            HandheldScenes(model: model)
        #endif
    }
}
