#if DEBUG && targetEnvironment(macCatalyst)
    import UIKit

    /// Whether the Mac app shows anything once it's open. No test drives it there, so it looks
    /// at its own window, says so and ends: with the launch argument `-looksAtItself YES`, as
    /// `Scripts/look.mjs` has it.
    @MainActor
    enum FirstLook {
        private static let patience = 60
        /// A white window has one colour, one with text and signs hundreds.
        private static let fewColours = 12

        static func begin() {
            guard UserDefaults.standard.bool(forKey: "looksAtItself") else { return }
            Task {
                var most = 0
                for second in 1...patience {
                    try? await Task.sleep(for: .seconds(1))
                    most = max(most, windows.map(colours).max() ?? 0)
                    if most > fewColours { end("The window shows something after \(second) s: \(most) colours.", 0) }
                }
                end("The window stayed empty for \(patience) s: \(windows.count) windows, \(most) colours.", 1)
            }
        }

        private static var windows: [UIWindow] {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        }

        private static func end(_ words: String, _ code: Int32) -> Never {
            FileHandle.standardError.write(Data((words + "\n").utf8))
            exit(code)
        }

        private static func colours(of window: UIWindow) -> Int {
            let size = window.bounds.size
            guard size.width > 0, size.height > 0 else { return 0 }
            let width = Int(size.width), height = Int(size.height)
            var pixels = [UInt32](repeating: 0, count: width * height)
            let isDrawn = pixels.withUnsafeMutableBytes { bytes in
                guard
                    let canvas = CGContext(
                        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                UIGraphicsPushContext(canvas)
                defer { UIGraphicsPopContext() }
                return window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            return isDrawn ? Set(pixels).count : 0
        }
    }
#endif
