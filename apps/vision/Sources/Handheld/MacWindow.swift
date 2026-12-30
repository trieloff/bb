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

    /// The second line of the window's title, as long as this is there. SwiftUI leaves its
    /// own out on the Mac.
    struct WindowSubtitle: UIViewRepresentable {
        let text: String

        func makeUIView(context: Context) -> Line { Line() }

        func updateUIView(_ line: Line, context: Context) { line.text = text }

        final class Line: UIView {
            var text = "" { didSet { if text != oldValue { show() } } }
            private weak var item: UINavigationItem?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window == nil { leave() } else { show() }
            }

            private func show() {
                guard window != nil, let item = navigationItem else { return }
                self.item = item
                Self.shown.setObject(self, forKey: item)
                item.subtitle = text
            }

            /// The next thread's may be there already, and stays.
            private func leave() {
                if let item, Self.shown.object(forKey: item) === self { item.subtitle = nil }
                item = nil
            }

            /// That of the screen it's on.
            private var navigationItem: UINavigationItem? {
                sequence(first: self as UIResponder, next: \.next)
                    .lazy.compactMap { ($0 as? UINavigationController)?.topViewController }
                    .first?.navigationItem
            }

            /// Whose text each title has.
            private static let shown = NSMapTable<UINavigationItem, Line>.weakToWeakObjects()
        }
    }

    /// What the main window shows, as the system writes a title and the line below it.
    struct WindowTitle: View {
        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places
        let shell: WebShell

        var body: some View {
            let thread = places.path(in: places.tab).last
            VStack(alignment: .leading, spacing: 0) {
                Text(thread.map { shell.title(of: $0) } ?? places.tab.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let line = thread.map(shell.subtitle), !line.isEmpty {
                    Text(line).font(.subheadline).foregroundStyle(Shade.softWords)
                }
            }
            .lineLimit(1)
            // The window is moved by it.
            .allowsHitTesting(false)
        }
    }

    extension WebShell {
        func title(of thread: ThreadReference) -> String {
            model.board.title(of: thread) ?? toolbar.header?.title ?? ""
        }

        /// The thread it belongs to, or else its project.
        func subtitle(of thread: ThreadReference) -> String {
            origin(of: thread).map { "↩ \($0.title)" }
                ?? model.board.thread(thread.threadID)?.projectName ?? ""
        }
    }

    /// What can be done with the thread in front, in the last button of the toolbar.
    struct ThreadMenuItem: View {
        @Environment(AppPlaces.self) private var places
        @Environment(\.colorScheme) private var colorScheme
        let shell: WebShell
        let thread: ThreadReference
        /// What it asks before it does something.
        @Binding var prompt: ThreadPrompt?

        var body: some View {
            let origin = shell.origin(of: thread)
            ThreadMenuButton(
                shell: shell, thread: thread,
                hand: ThreadHand(board: shell.model.board, prompt: $prompt) { _, _ in places.leave() },
                first: origin.map { [shell.way(to: $0, from: thread, in: places)] } ?? [],
                place: { corner }
            ) {
                Label { Text("Thread") } icon: {
                    Image(uiImage: .inBar("ellipsis", isFaint: shell.phase != .ready, in: colorScheme))
                }
            }
            .help("Thread actions")
        }

        private var corner: CGRect {
            let width = shell.webView.window?.bounds.width ?? 0
            return CGRect(x: width - 44, y: 8, width: 36, height: 36)
        }
    }
#endif
