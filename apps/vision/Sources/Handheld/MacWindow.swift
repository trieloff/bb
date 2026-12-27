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

    /// See `windowTheme`.
    struct WindowTheme: UIViewRepresentable {
        let theme: ColorScheme?

        func makeUIView(context: Context) -> Dresser { Dresser() }

        func updateUIView(_ dresser: Dresser, context: Context) {
            dresser.style = theme.map(UIUserInterfaceStyle.init) ?? .unspecified
        }

        final class Dresser: UIView {
            var style = UIUserInterfaceStyle.unspecified { didSet { if style != oldValue { dress() } } }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                dress()
            }

            private func dress() { window?.overrideUserInterfaceStyle = style }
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

    /// What can be done with the thread in front, in the last button of the toolbar.
    struct ThreadMenuItem: View {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let thread: ThreadReference

        var body: some View {
            let origin = shell.origin(of: thread)
            ThreadMenuButton(
                shell: shell,
                first: origin.map { [shell.way(to: $0, from: thread, in: places)] } ?? [],
                place: { corner }
            ) {
                Label("Thread", systemImage: "ellipsis")
            }
            .help("Thread actions")
        }

        private var corner: CGRect {
            let width = shell.webView.window?.bounds.width ?? 0
            return CGRect(x: width - 44, y: 8, width: 36, height: 36)
        }
    }
#endif
