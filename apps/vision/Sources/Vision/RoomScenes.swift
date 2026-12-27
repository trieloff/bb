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
        .opensBesideTheMainWindow()

        WindowGroup("Design", id: WindowID.design, for: RoomKey.self) { _ in
            DesignWindow()
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        .defaultSize(width: 1200, height: 960)
        .restorationBehavior(.disabled)
        // In front of it, the question's answers would be out of reach.
        .opensBesideTheMainWindow()

        WindowGroup("Talk", id: WindowID.talk, for: RoomKey.self) { _ in
            TalkWindow()
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        // It has the talk's own ground.
        .windowStyle(.plain)
        .defaultSize(width: 430, height: 660)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .opensBesideTheMainWindow()

        // Opened with one fixed value, so there's a single one.
        WindowGroup("Overview", id: WindowID.overview, for: RoomKey.self) { _ in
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

        WindowGroup("Eye", id: WindowID.eye, for: RoomKey.self) { _ in
            EyeVolume()
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(EyeVolume.size, in: .meters)
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
    }
}

extension Scene {
    fileprivate func opensBesideTheMainWindow() -> some Scene {
        defaultWindowPlacement { _, context in
            if let main = context.windows.first(where: { $0.id == WindowID.main }) {
                return WindowPlacement(.trailing(main))
            }
            return WindowPlacement(.none)
        }
    }
}

/// The identity of a window that there's one of.
enum RoomKey: String, Codable, Hashable { case only }
