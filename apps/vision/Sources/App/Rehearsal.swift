#if DEBUG
    import Observation
    import SwiftUI
    import UIKit

    /// Lets the UI tests share a launch. Before each, the stand-in server has the
    /// app begin anew: with nothing it remembers, and a model and views of their
    /// own. Only a debug build with the launch argument
    /// `-rehearse <address of the server>` does so.
    @MainActor
    @Observable
    final class Rehearsal {
        /// What a test begins with.
        private struct Order: Decodable {
            /// Nil begins without a server.
            let server: URL?
            let path: String
            let links: String
            /// See `Fold.pretended`.
            let fold: Double
            /// How many seconds something done can be taken back, if the test depends on it.
            let undoTime: Double?
            /// Nearly all go without, as it would stay on the Lock Screen.
            let hasLiveActivity: Bool
            /// Whether the system ends the page while the app is in the background, as
            /// it does when others need the memory.
            let losesPage: Bool
            /// How the person has their device: "dark", "large", "contrast" and "voice", which has
            /// strips and tables be one thing each as with VoiceOver. With "busy" the app has
            /// little time for a card once it's dragged over the others.
            let looks: Set<String>
        }

        static let shared = Rehearsal()

        /// Nil until the first test asks for one, so that the app starts as ever.
        private(set) var model: AppModel?
        @ObservationIgnored private var opening: CheckedContinuation<Void, Never>?
        @ObservationIgnored private let network = URLSession(configuration: .ephemeral)

        /// The next page's, with nothing in it yet.
        @ObservationIgnored private var nextWebView: PageWebView?

        /// How many windows there are beside the main one.
        @ObservationIgnored fileprivate var others = 0

        private(set) var isHurried = false
        /// Whether what goes away by itself stays for long. On a slow Mac it would be gone
        /// before a test gets to it.
        @ObservationIgnored private var lingers = false
        private static let longTime = Duration.seconds(120)
        @ObservationIgnored private var losesPage = false
        @ObservationIgnored private var looks: Set<String> = []
        fileprivate var hasVoiceOver: Bool { looks.contains("voice") }

        /// The server the tests are at; nil outside of one.
        @ObservationIgnored private var server: URL?
        @ObservationIgnored private var watch: ColumnWatch?

        /// Tells the server how wide the column of a thread that opens was in each frame. A test
        /// only gets to see what comes of it.
        func watch(_ column: UIView) {
            guard let server else { return }
            watch = ColumnWatch(column) { [network] widths in
                var request = URLRequest(url: server.appending(path: "stand-in/widths"))
                request.httpMethod = "POST"
                request.httpBody = try? JSONEncoder().encode(widths)
                let report = request
                Task { _ = try? await network.data(for: report) }
            }
        }

        private init() {
            guard let address = UserDefaults.standard.string(forKey: "rehearse"),
                let server = URL(string: address)
            else { return }
            self.server = server
            isHurried = !UserDefaults.standard.bool(forKey: "animated")
            lingers = UserDefaults.standard.bool(forKey: "lingers")
            if lingers {
                InboxFocus.usualTickTime = Self.longTime
                LinkStrip.moment = Self.longTime
            }
            // Of a test that failed.
            UserDefaults.standard.removeObject(forKey: "pretendFold")
            hurry()
            Task { await follow(server) }
            Task { await losePages() }
        }

        private func losePages() async {
            let leaving = NotificationCenter.default.notifications(
                named: UIApplication.didEnterBackgroundNotification
            ).map { _ in () }
            let end = Selector(("_killWebContentProcessAndResetState"))
            for await _ in leaving where losesPage {
                for case let page as PageWebView in Self.windows.flatMap(Self.views)
                where page.responds(to: end) {
                    page.perform(end)
                    page.navigationDelegate?.webViewWebContentProcessDidTerminate?(page)
                }
            }
        }

        /// The main window shows this model.
        func hasOpened(with model: AppModel) {
            guard model === self.model else { return }
            opening?.resume()
            opening = nil
        }

        /// While something reads the app's accessibility, as UI tests do, WebKit
        /// takes over a second to start a process for a page. So the next one is
        /// started ahead.
        func takeWebView() -> PageWebView? {
            guard model != nil else { return nil }
            defer {
                nextWebView = WebShell.makeWebView()
                nextWebView?.evaluateJavaScript("0")
            }
            return nextWebView
        }

        private func follow(_ server: URL) async {
            var next = URLRequest(url: server.appending(path: "stand-in/next"))
            next.timeoutInterval = 60 * 60
            var begun = URLRequest(url: server.appending(path: "stand-in/begun"))
            begun.httpMethod = "POST"
            while !Task.isCancelled {
                do {
                    let order = try JSONDecoder().decode(
                        Order.self, from: try await network.data(for: next).0)
                    try await begin(order)
                    _ = try await network.data(for: begun)
                } catch {
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }

        private func begin(_ order: Order) async throws {
            Self.windows.forEach(Self.clear)
            if order.looks != looks {
                looks = order.looks
                PinDrag.whenOver = looks.contains("busy") ? { Self.keepBusy() } : nil
                Self.windows.forEach { Self.show(looks, in: $0) }
                await rest()
            }
            let last = self.model

            DraftStore.forgetAll()
            let defaults = UserDefaults.standard
            defaults.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
            Bundle.main.bundleIdentifier.map(defaults.removePersistentDomain)
            RecentSearches.shared.clear()
            ThreadCovers.forget("test")
            ThreadWater.forget("test")
            ProjectPictures.forget("test")
            ThreadTopics.forget("test")
            ThreadWords.forget("test")
            if let server = order.server {
                let profile = ServerProfile(
                    id: "test", label: "Test", serverURL: server, mode: .direct)
                defaults.set(try JSONEncoder().encode([profile]), forKey: "servers")
            }
            PageCamera.standIn = order.server
            Rex.standIn = order.server
            defaults.set(order.links, forKey: "openLinks")
            defaults.set(order.fold, forKey: "pretendFold")
            defaults.set(order.hasLiveActivity, forKey: Preference.liveActivity)
            losesPage = order.losesPage

            let model = AppModel()
            if let time = order.undoTime {
                model.board.undoTime = .seconds(time)
                model.board.desk.holdTime = .seconds(min(time, AttentionAnswer.holdTime))
            } else if lingers {
                model.board.undoTime = Self.longTime
                model.board.desk.holdTime = Self.longTime
            }
            // Not the page this window had last.
            if order.server != nil { model.requestedPage = .init(path: "/") }
            await withCheckedContinuation { opening in
                self.opening = opening
                self.model = model
            }
            await rest()
            // Only now that its views are gone: SwiftUI's list ends the app if it's emptied
            // and replaced at once.
            last?.board.attach(nil)
            await otherWindowsClose()
            // As a link does, which goes from the list to the page on a phone.
            if order.path != "/" { model.requestedPage = .init(path: order.path) }
        }

        /// Those a test left open, or that the system brought back at the launch, go
        /// by themselves. See `Rehearsed`.
        private func otherWindowsClose() async {
            let end = ContinuousClock.now + .seconds(2)
            while others > 0, ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(20))
            }
        }

        /// Until the app has nothing left to do for now, with its views laid out and
        /// drawn. What it's asked before may pass them by.
        private func rest() async {
            await withCheckedContinuation { resting in
                let afterDrawing = 3_000_000
                let observer = CFRunLoopObserverCreateWithHandler(
                    nil, CFRunLoopActivity.beforeWaiting.rawValue, false, afterDrawing
                ) { _, _ in resting.resume() }
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            }
        }

        private static var windows: [UIWindow] {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
        }

        private static var work: Timer?

        /// Takes nine tenths of the time for three seconds, as a long list or a slow Mac may.
        /// Not before a drag has begun: the system would open the card's menu instead.
        private static func keepBusy() {
            work?.invalidate()
            let end = Date.now.addingTimeInterval(3)
            let work = Timer(timeInterval: 0.3, repeats: true) {
                if Date.now < end { usleep(270_000) } else { $0.invalidate() }
            }
            RunLoop.main.add(work, forMode: .common)
            self.work = work
        }

        /// Of the simulator's own settings, a test can't change these while the app runs.
        private static func show(_ looks: Set<String>, in window: UIWindow) {
            // The window's own is for the theme chosen in bb. See `WindowTheme`.
            window.windowScene?.traitOverrides.remove(UITraitUserInterfaceStyle.self)
            if looks.contains("dark") {
                window.windowScene?.traitOverrides.userInterfaceStyle = .dark
            }
            window.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            window.traitOverrides.remove(UITraitAccessibilityContrast.self)
            if looks.contains("large") {
                window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraLarge
            }
            if looks.contains("contrast") { window.traitOverrides.accessibilityContrast = .high }
        }

        /// Puts away what a test left open over a window: the keyboard, menus,
        /// alerts and sheets.
        private static func clear(_ window: UIWindow) {
            window.endEditing(true)
            for view in views(in: window) {
                for case let menu as UIContextMenuInteraction in view.interactions {
                    menu.dismissMenu()
                }
            }
            window.rootViewController?.dismiss(animated: false)
        }

        private static func views(in window: UIWindow) -> [UIView] {
            var views: [UIView] = [window]
            var next = 0
            while next < views.count {
                views += views[next].subviews
                next += 1
            }
            return views
        }

        /// What's scrolled would glide on for two seconds, which a test waits for.
        private static func stopGliding(_ view: UIView) {
            guard let view = view as? UIScrollView, view.isDecelerating else { return }
            let insets = view.adjustedContentInset
            let end = view.contentSize.height + insets.bottom - view.bounds.height
            // From beyond its ends it comes back by itself.
            guard view.contentOffset.y > -insets.top, view.contentOffset.y < end else { return }
            view.setContentOffset(view.contentOffset, animated: false)
        }

        /// A test waits for each animation to end before it goes on.
        private func hurry() {
            guard isHurried else { return }
            UIView.setAnimationsEnabled(false)
            Task {
                let shown = NotificationCenter.default.notifications(
                    named: UIWindow.didBecomeVisibleNotification)
                Self.windows.forEach { $0.layer.speed = Self.haste }
                for await window in shown.map({ $0.object as? UIWindow }) {
                    window?.layer.speed = Self.haste
                }
            }
            Task {
                while (try? await Task.sleep(for: .milliseconds(100))) != nil {
                    Self.windows.flatMap(Self.views).forEach(Self.stopGliding)
                }
            }
        }

        private static let haste: Float = 20
    }

    /// Looks at a view with each frame for a second.
    @MainActor
    private final class ColumnWatch: NSObject {
        private weak var column: UIView?
        private let tell: ([Double]) -> Void
        private var widths: [Double] = []
        private var end = CACurrentMediaTime() + 1

        init(_ column: UIView, tell: @escaping ([Double]) -> Void) {
            self.column = column
            self.tell = tell
            super.init()
            CADisplayLink(target: self, selector: #selector(look)).add(to: .main, forMode: .common)
        }

        @objc private func look(_ link: CADisplayLink) {
            guard let column, column.window != nil, CACurrentMediaTime() < end else {
                link.invalidate()
                return tell(widths)
            }
            let width = Double(column.bounds.width)
            if width != widths.last { widths.append(width) }
        }
    }

    /// Has the main window begin anew whenever a UI test does, and closes the others.
    struct Rehearsed: ViewModifier {
        @Environment(AppModel.self) private var first
        @Environment(\.dismiss) private var dismiss
        var isMain = false

        func body(content: Content) -> some View {
            let model = Rehearsal.shared.model ?? first
            content
                .onAppear { if isMain { Rehearsal.shared.hasOpened(with: model) } }
                .environment(model)
                .environment(\.pretendsVoiceOver, Rehearsal.shared.hasVoiceOver)
                .transaction { if Rehearsal.shared.isHurried { $0.disablesAnimations = true } }
                .id(ObjectIdentifier(model))
                .onAppear { if !isMain { Rehearsal.shared.others += 1 } }
                .onDisappear { if !isMain { Rehearsal.shared.others -= 1 } }
                .onChange(of: ObjectIdentifier(model)) { if !isMain { dismiss() } }
        }
    }
#endif
