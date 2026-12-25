import SwiftUI
import Testing
import UIKit
import WebKit

@testable import BBVision

@MainActor
struct PageParkingTests {
    /// WebKit takes a page out of a window for hidden, and silences it.
    @Test func keepsAPageVisibleWhenItsViewGoes() async throws {
        let (window, shell) = try pageInAWindow()
        func isHidden() async throws -> Bool? {
            try await shell.webView.evaluateJavaScript("document.hidden") as? Bool
        }
        let place = Place()
        window.rootViewController = UIHostingController(rootView: Root(shell: shell, place: place))
        window.isHidden = false
        shell.webView.loadHTMLString("<p>Hello</p>", baseURL: nil)
        try await Task.sleep(for: .seconds(1))
        #expect(shell.webView.superview is ComposerHost)
        #expect(try await isHidden() == false)

        place.showsPage = false
        try await Task.sleep(for: .seconds(1))
        #expect(shell.webView.superview != nil && !(shell.webView.superview is ComposerHost))
        #expect(shell.webView.window === window)
        #expect(try await isHidden() == false)

        place.showsPage = true
        try await Task.sleep(for: .seconds(1))
        #expect(shell.webView.superview is ComposerHost)
        window.isHidden = true
    }

    /// What covers a window has a place, too, and may take the first one out of it.
    @Test(arguments: [true, false])
    func goesOnToAPlaceThatIsInAWindow(leavesTheFirst: Bool) throws {
        let (window, shell) = try pageInAWindow()
        let (own, covering) = (ParkingView(), ParkingView())
        own.shell = shell
        covering.shell = shell
        window.isHidden = false
        window.addSubview(own)
        #expect(shell.webView.superview === own)

        window.addSubview(covering)
        if leavesTheFirst {
            own.removeFromSuperview()
            #expect(shell.webView.superview === covering)
            window.addSubview(own)
        } else {
            shell.webView.removeFromSuperview()
            covering.addSubview(shell.webView)
        }
        covering.removeFromSuperview()
        #expect(shell.webView.superview === own)
        window.isHidden = true
    }

    /// The page tells where its message box is while its own size is still on the
    /// way, such as when it goes from a thread to the settings.
    @Test func keepsItsHeightWhateverThePageSaysOfTheBox() async throws {
        let (window, shell) = try pageInAWindow()
        let host = ComposerHost()
        host.frame = window.bounds
        window.addSubview(host)
        window.isHidden = false
        host.hold(shell)
        try await show(in: shell)

        for viewport in [40.0, 120, 400, 2000] {
            shell.composer.receive(try Self.box(viewport: viewport))
            host.setNeedsUpdateProperties()
            host.layoutIfNeeded()
            #expect(shell.webView.frame == host.bounds, "A viewport of \(viewport)")
        }
        window.isHidden = true
    }

    /// Until the page has made room for the keyboard, it has its box behind it.
    @Test func keepsTheBoxInViewWhileSomebodyWrites() async throws {
        let (window, shell) = try pageInAWindow()
        let host = ComposerHost()
        host.frame = window.bounds
        window.addSubview(host)
        window.isHidden = false
        host.hold(shell)
        try await show(in: shell)
        let box = try #require(host.subviews.dropFirst().first)

        shell.composer.began()
        for y in [500.0, 290] {
            shell.composer.receive(try Self.box(viewport: 400, y: y))
            host.setNeedsUpdateProperties()
            host.layoutIfNeeded()
            #expect(!box.isHidden && host.bounds.contains(box.frame), "\(y): \(box.frame)")
        }
        window.isHidden = true
    }

    @Test func leavesThePageAloneOnceAnotherViewHasIt() async throws {
        let (window, shell) = try pageInAWindow()
        let hosts = [ComposerHost(), ComposerHost()]
        for host in hosts {
            host.frame = window.bounds
            window.addSubview(host)
        }
        window.isHidden = false
        hosts[0].hold(shell)
        try await show(in: shell)
        hosts[1].hold(shell)
        hosts[0].removeFromSuperview()

        shell.composer.receive(try Self.box(viewport: 400))
        for host in hosts {
            host.setNeedsUpdateProperties()
            host.updatePropertiesIfNeeded()
        }
        #expect(shell.webView.superview === hosts[1])
        window.isHidden = true
    }

    /// Every tab has a place for the page, and all but one are out of the window.
    @Test func leavesThePageAloneFromOutsideOfTheWindow() throws {
        let (window, shell) = try pageInAWindow()
        let (host, other) = (ComposerHost(), ComposerHost())
        window.addSubview(host)
        window.isHidden = false
        host.hold(shell)
        other.hold(shell)
        #expect(shell.webView.superview === host)
        window.addSubview(other)
        #expect(shell.webView.superview === other)
        window.isHidden = true
    }

    /// Going back, both threads are in the window for a while.
    @Test func handsThePageOnToTheOneThatStays() throws {
        let (window, shell) = try pageInAWindow()
        let (host, other) = (ComposerHost(), ComposerHost())
        window.isHidden = false
        for next in [other, host] {
            window.addSubview(next)
            next.hold(shell)
        }
        other.hold(shell)
        #expect(shell.webView.superview === other)
        other.removeFromSuperview()
        #expect(shell.webView.superview === host)
        window.isHidden = true
    }

    private func show(in shell: WebShell) async throws {
        let ready = #"webkit.messageHandlers.bbShell.postMessage('{"type":"ready","path":"/"}')"#
        shell.webView.loadHTMLString(
            "<p>Hello</p><script>\(ready)</script>", baseURL: shell.profile.serverURL)
        for _ in 0..<250 where shell.phase != .ready {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(shell.phase == .ready)
    }

    /// What a page with this height says of its message box.
    private static func box(viewport: Double, y: Double = 500) throws -> PageComposer.State {
        let control: [String: Any] = [
            "id": "send", "kind": "send", "title": "Send", "isOn": false, "isMenu": false,
            "isDisabled": false, "opensPanel": false,
        ]
        let state: [String: Any] = [
            "path": "/", "isAway": false,
            "frame": ["x": 16, "y": y, "width": 300, "height": 94, "viewport": viewport],
            "placeholder": "Ask anything", "isCollapsed": false, "isCompact": true,
            "isCovered": false, "isFocused": false, "isLeft": false, "isSuggesting": false,
            "isLocked": false, "isDisabled": false, "controls": [Any](), "submit": control,
            "notices": [Any](), "suggestions": NSNull(), "attachments": [Any](),
            "attachmentCount": 0,
        ]
        return try JSONDecoder().decode(
            PageComposer.State.self, from: JSONSerialization.data(withJSONObject: state))
    }

    private func pageInAWindow() throws -> (UIWindow, WebShell) {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PageParkingTests")!,
            credentials: CredentialStore(service: "PageParkingTests"))
        let shell = WebShell(
            profile: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://parking.example.test")!,
                mode: .direct),
            path: "/", model: model, style: PageStyle(usesGlass: false), textScale: 1)
        return (window, shell)
    }

    @Observable
    fileprivate final class Place { var showsPage = true }

    private struct Root: View {
        let shell: WebShell
        let place: Place

        var body: some View {
            ZStack { if place.showsPage { ShellWebView(shell: shell) } }
                .background { PageParking(shell: shell) }
        }
    }
}
