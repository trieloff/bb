import SwiftUI

/// The windows on iPhone and iPad. An iPad opens threads in windows of their
/// own; an iPhone has the one.
struct HandheldScenes: Scene {
    let model: AppModel

    var body: some Scene {
        // Always the same value, so asking for it brings the one main window
        // forward instead of making another.
        WindowGroup("bb", id: WindowID.main, for: MainWindowKey.self) { _ in
            MainWindow()
                .modifier(KeepsFlock())
                #if DEBUG
                    .modifier(Rehearsed(isMain: true))
                #endif
                .environment(model)
        } defaultValue: {
            .only
        }
        WindowGroup("Thread", id: WindowID.thread, for: ThreadReference.self) { reference in
            ThreadWindow(reference: reference.wrappedValue)
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
    }
}

/// The main window's identity as a window.
enum MainWindowKey: String, Codable, Hashable { case only }
