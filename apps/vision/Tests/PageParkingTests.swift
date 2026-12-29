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
        #expect(await soon { shell.webView.superview is PageHost })
        #expect(try await soon { try await isHidden() == false })

        place.showsPage = false
        #expect(await soon { shell.webView.superview != nil && !(shell.webView.superview is PageHost) })
        #expect(shell.webView.window === window)
        // WebKit would only tell a moment later.
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await isHidden() == false)

        place.showsPage = true
        #expect(await soon { shell.webView.superview is PageHost })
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

    @Test func leavesThePageAloneOnceAnotherViewHasIt() throws {
        let (window, shell) = try pageInAWindow()
        let hosts = [PageHost(), PageHost()]
        for host in hosts {
            host.frame = window.bounds
            window.addSubview(host)
        }
        window.isHidden = false
        for host in hosts { host.hold(shell) }
        hosts[0].removeFromSuperview()
        #expect(shell.webView.superview === hosts[1])
        window.isHidden = true
    }

    /// Every tab has a place for the page, and all but one are out of the window.
    @Test func leavesThePageAloneFromOutsideOfTheWindow() throws {
        let (window, shell) = try pageInAWindow()
        let (host, other) = (PageHost(), PageHost())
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
        let (host, other) = (PageHost(), PageHost())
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
            path: "/", model: model, style: PageStyle(usesGlass: false))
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
