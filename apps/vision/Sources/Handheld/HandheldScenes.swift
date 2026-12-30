import SwiftUI

/// The windows on iPhone, iPad and Mac. An iPad and a Mac open threads in windows of
/// their own; an iPhone has the one.
struct HandheldScenes: Scene {
    let model: AppModel

    var body: some Scene {
        // Always the same value, so asking for it brings the one main window
        // forward instead of making another.
        WindowGroup(Word.app, id: WindowID.main, for: MainWindowKey.self) { _ in
            MainWindow()
                #if targetEnvironment(macCatalyst)
                    .modifier(MacWindow())
                #else
                    .modifier(KeepsFlock())
                #endif
                #if DEBUG
                    .modifier(Rehearsed(isMain: true))
                #endif
                .environment(model)
        } defaultValue: {
            .only
        }
        .commands { AppCommands(model: model) }
        .windowResizability(.contentMinSize)
        WindowGroup("Thread", id: WindowID.thread, for: ThreadReference.self) { reference in
            ThreadWindow(reference: reference.wrappedValue)
                #if targetEnvironment(macCatalyst)
                    .modifier(MacWindow())
                #endif
                #if DEBUG
                    .modifier(Rehearsed())
                #endif
                .environment(model)
        }
        #if targetEnvironment(macCatalyst)
            .windowResizability(.contentMinSize)
        #endif
    }
}

/// The main window's identity as a window.
enum MainWindowKey: String, Codable, Hashable { case only }
