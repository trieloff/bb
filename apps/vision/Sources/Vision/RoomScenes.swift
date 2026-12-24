import SwiftUI

/// The windows on Apple Vision Pro.
struct RoomScenes: Scene {
    let model: AppModel

    var body: some Scene {
        // One main window: a second would show the same server and threads.
        Window("bb", id: WindowID.main) {
            MainWindow()
                #if DEBUG
                    .modifier(Rehearsed(isMain: true))
                #endif
                .environment(model)
        }
        .defaultSize(width: 1500, height: 960)
        .windowResizability(.contentMinSize)

        WindowGroup("Thread", id: WindowID.thread, for: ThreadReference.self) { reference in
            ThreadWindow(reference: reference.wrappedValue)
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        .defaultSize(width: 1000, height: 960)
        .windowResizability(.contentMinSize)
        .defaultWindowPlacement { _, context in
            if let main = context.windows.first(where: { $0.id == WindowID.main }) {
                return WindowPlacement(.trailing(main))
            }
            return WindowPlacement(.none)
        }

        // Opened with one fixed value, so there's a single one.
        WindowGroup("Overview", id: WindowID.overview, for: OverviewKey.self) { _ in
            OverviewVolume()
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(OverviewVolume.size, in: .meters)
        // As large as the main window's text, from any distance.
        .defaultWorldScaling(.dynamic)
        .defaultWindowPlacement { _, context in
            if let main = context.windows.first(where: { $0.id == WindowID.main }) {
                return WindowPlacement(.leading(main))
            }
            return WindowPlacement(.none)
        }
    }
}

/// The overview's identity as a window.
enum OverviewKey: String, Codable, Hashable { case only }
