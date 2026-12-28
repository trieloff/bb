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

    /// As a PNG; nil for one that can't be drawn, or is lower than `least`.
    static func png(of data: Data, least: Double = badge) async -> Data? {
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
        return try? await view.takeSnapshot(configuration: nil).pngData()
    }

    private static let script = """
        const picture = new Image();
        picture.src = source;
        await picture.decode();
        document.body.style.margin = "0";
        picture.style.cssText = "display:block;width:100%";
        document.body.replaceChildren(picture);
        return [picture.naturalWidth, picture.naturalHeight];
        """
}
