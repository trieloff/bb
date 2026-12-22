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
        // One main window: a second would show the same server and threads.
        Window("bb", id: WindowID.main) {
            MainWindow().environment(model)
        }
        .defaultSize(width: 1500, height: 960)
        .windowResizability(.contentMinSize)

        WindowGroup("Thread", id: WindowID.thread, for: ThreadReference.self) { reference in
            ThreadWindow(reference: reference.wrappedValue).environment(model)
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
        WindowGroup("Agents", id: WindowID.agents, for: AgentsBoard.self) { _ in
            AgentsVolume().environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(AgentsVolume.size, in: .meters)
        .defaultWindowPlacement { _, context in
            if let main = context.windows.first(where: { $0.id == WindowID.main }) {
                return WindowPlacement(.leading(main))
            }
            return WindowPlacement(.none)
        }
    }
}

/// The agents volume's identity as a window.
enum AgentsBoard: String, Codable, Hashable { case all }
