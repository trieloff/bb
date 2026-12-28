import UIKit
import WebKit

/// An SVG as a picture like any other: the system reads none of its own accord. WebKit draws
/// it as it does in a page's `<img>`, where it can run nothing and load nothing.
@MainActor
enum DrawnPicture {
    /// How many pixels its long side gets.
    private static let side = 1800.0
    /// What's lower is a badge, and says nothing as large as a picture.
    static let badge = 40.0

    nonisolated static func isDrawing(_ data: Data) -> Bool {
        let start = String(decoding: data.prefix(4096), as: UTF8.self)
        return start.contains(/<svg[\s>]/.ignoresCase()) && !start.contains(/<html[\s>]/.ignoresCase())
    }

    /// WebKit gave back nothing but clear pixels. It may do better another time, unless there's
    /// nothing in the drawing.
    struct NothingShows: Error {}

    /// How long to wait before each further look at one that's still empty.
    private static let waits: [Duration] = [.milliseconds(100), .milliseconds(300), .milliseconds(900)]

    /// As a PNG; nil for one that can't be drawn, or is lower than `least`.
    static func png(of data: Data, least: Double = badge) async throws -> Data? {
        // Nothing is drawn outside of a window.
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first
        guard let window else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), configuration: configuration)
        (view.isOpaque, view.backgroundColor) = (false, .clear)
        view.scrollView.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        #if os(iOS)
            // At the top of a window, the system would blur and darken what's below the clock.
            let scroll = view.scrollView
            for effect in [scroll.topEdgeEffect, scroll.leftEdgeEffect, scroll.bottomEdgeEffect, scroll.rightEdgeEffect] {
                effect.isHidden = true
            }
        #endif
        let dark = UIView()
        dark.clipsToBounds = true
        dark.isUserInteractionEnabled = false
        dark.accessibilityElementsHidden = true
        dark.addSubview(view)
        window.insertSubview(dark, at: 0)
        defer { dark.removeFromSuperview() }
        let source = "data:image/svg+xml;base64,\(data.base64EncodedString())"
        let answer = try? await view.callAsyncJavaScript(
            script, arguments: ["source": source], in: nil, contentWorld: .defaultClient)
        guard let size = answer as? [Double], size.count == 2, size[0] > 0, size[1] >= least else { return nil }
        let scale = side / max(size[0], size[1]) / view.traitCollection.displayScale
        view.frame.size = CGSize(width: (size[0] * scale).rounded(), height: (size[1] * scale).rounded())
        // On a busy device, WebKit may hand out a picture of the page before it has drawn it.
        for wait in [.zero] + waits {
            try await Task.sleep(for: wait)
            _ = try? await view.callAsyncJavaScript(painted, in: nil, contentWorld: .defaultClient)
            if let picture = try? await view.takeSnapshot(configuration: nil), let image = picture.cgImage,
                await !isClear(image)
            {
                return picture.pngData()
            }
        }
        throw NothingShows()
    }

    /// Whether there's nothing to see in it.
    @concurrent
    nonisolated static func isClear(_ picture: CGImage) async -> Bool {
        let (width, height) = (picture.width, picture.height)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        guard let context, let pixels = context.data else { return false }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        // The first is clear, and each is like the one before.
        return pixels.load(as: UInt8.self) == 0 && memcmp(pixels, pixels + 1, width * height - 1) == 0
    }

    /// Two frames later what's there has been painted. A page that isn't shown gets no frames,
    /// so it doesn't wait for them forever.
    private static let painted = """
        const frame = () => new Promise((resolve) => requestAnimationFrame(resolve));
        const twoFrames = frame().then(frame);
        await Promise.race([twoFrames, new Promise((resolve) => setTimeout(resolve, 1000))]);
        """

    private static let script = """
        const picture = new Image();
        picture.decoding = "sync";
        picture.src = source;
        await picture.decode();
        document.body.style.margin = "0";
        picture.style.cssText = "display:block;width:100%";
        document.body.replaceChildren(picture);
        return [picture.naturalWidth, picture.naturalHeight];
        """
}
