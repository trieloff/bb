#if os(iOS)
    import Foundation
    import SwiftUI
    import Testing
    import UIKit

    @testable import BBVision

    @MainActor
    struct WindowThemeTests {
        private let suite = "WindowThemeTests"

        private func shell(of defaults: UserDefaults) -> WebShell {
            WebShell(
                profile: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://theme.example.test")!,
                    mode: .direct),
                path: "/",
                model: AppModel(
                    defaults: defaults, credentials: CredentialStore(service: suite)),
                style: PageStyle(usesGlass: false))
        }

        private func choose(_ theme: String, in shell: WebShell) async throws {
            let message = "JSON.stringify({ type: 'theme', theme: '\(theme)' })"
            _ = try await shell.webView.evaluateJavaScript(
                "window.webkit.messageHandlers.bbPage.postMessage(\(message)); true")
        }

        /// The page only says it once it has loaded, long after the window is there.
        @Test func keepsTheThemeChosenInBB() async throws {
            let defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = shell(of: defaults)
            let staged = try Staged(first.webView)
            defer { withExtendedLifetime(staged) {} }
            first.webView.loadHTMLString("<p>Hello</p>", baseURL: first.profile.serverURL)
            for _ in 0..<1500 where first.webView.isLoading || first.webView.estimatedProgress < 1 {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(first.theme == nil)
            for (name, theme) in [("dark", ColorScheme.dark), ("light", .light), ("system", nil)] {
                try await choose(name, in: first)
                for _ in 0..<1500 where first.theme != theme {
                    try await Task.sleep(for: .milliseconds(20))
                }
                #expect(first.theme == theme)
                #expect(shell(of: defaults).theme == theme, "The next window begins without it")
            }
        }

        /// What the window has from the start shows at once.
        @Test func dressesANewWindow() throws {
            let staged = try StagedWindow(size: CGSize(width: 300, height: 300))
            staged.window.rootViewController = UIHostingController(
                rootView: Color.clear.windowTheme(.dark))
            staged.window.isHidden = false
            staged.window.layoutIfNeeded()
            #expect(staged.window.overrideUserInterfaceStyle == .dark)
        }
    }
#endif
