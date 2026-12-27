#if targetEnvironment(macCatalyst)
    import SwiftUI

    /// A window on the Mac, with the system's title and toolbar. It's never too small for
    /// the sidebar, the thread and the inspector at once.
    struct MacWindow: ViewModifier {
        func body(content: Content) -> some View {
            content.frame(minWidth: 900, minHeight: 560).background { TitlebarDresser() }
        }
    }

    private struct TitlebarDresser: UIViewRepresentable {
        func makeUIView(context: Context) -> Dresser { Dresser() }

        func updateUIView(_ dresser: Dresser, context: Context) {}

        final class Dresser: UIView {
            override func didMoveToWindow() {
                super.didMoveToWindow()
                window?.windowScene?.titlebar?.toolbarStyle = .unified
            }
        }
    }

    /// What can be done with the thread in front.
    struct ThreadMenuItem: View {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let thread: ThreadReference

        var body: some View {
            let origin = shell.origin(of: thread)
            ThreadMenuButton(
                shell: shell,
                first: origin.map { [shell.way(to: $0, from: thread, in: places)] } ?? []
            ) {
                Label("Thread", systemImage: "ellipsis").labelStyle(.iconOnly)
                    .frame(width: 28, height: 28).contentShape(.rect)
            }
            .help("Thread actions")
        }
    }
#endif
