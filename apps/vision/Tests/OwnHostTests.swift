#if os(iOS)
    import SwiftUI
    import Testing
    import UIKit

    @testable import BBVision

    @MainActor
    struct OwnHostTests {
        @MainActor
        private final class Seen {
            var row: ColorScheme?
            var hosted: ColorScheme?
        }

        private struct Note: View {
            @Environment(\.colorScheme) private var scheme
            let note: (ColorScheme) -> Void

            var body: some View {
                Color.clear.frame(height: 40).onChange(of: scheme, initial: true) { note(scheme) }
            }
        }

        private struct Rows: View {
            let seen: Seen

            var body: some View {
                List {
                    Note { seen.row = $0 }
                    OwnHost { _, _ in nil } content: { Note { seen.hosted = $0 } }
                }
            }
        }

        /// White words on a light list, or black ones on a dark one, can't be read.
        @Test func turnsLightAndDarkWithItsList() async throws {
            let seen = Seen()
            let staged = try StagedWindow(size: CGSize(width: 390, height: 600))
            defer { withExtendedLifetime(staged) {} }
            staged.window.overrideUserInterfaceStyle = .dark
            staged.window.rootViewController = UIHostingController(rootView: Rows(seen: seen))
            staged.window.isHidden = false
            #expect(await soon { seen.row == .dark && seen.hosted == .dark })
            for (style, scheme) in [(UIUserInterfaceStyle.light, ColorScheme.light), (.dark, .dark)] {
                staged.window.overrideUserInterfaceStyle = style
                #expect(await soon { seen.row == scheme })
                #expect(await soon(within: .seconds(10)) { seen.hosted == scheme })
            }
        }
    }
#endif
