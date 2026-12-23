import SwiftUI
import Testing
import UIKit
import WebKit

@testable import BBVision

@MainActor
struct PageParkingTests {
    /// WebKit takes a page out of a window for hidden, and silences it.
    @Test func keepsAPageVisibleWhenItsViewGoes() async throws {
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
