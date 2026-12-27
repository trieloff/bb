import Foundation

/// `CodeFont` for pages. They draw in a process of their own, which knows none of the app's
/// fonts, so its letters go along with their styles. Without the signs of Nerd Fonts that
/// aren't in a prompt: those are most of the file. `Scripts/page-fonts.sh` makes them.
enum PageFont {
    static let family = "FiraCode Nerd Font"

    static let css = [("Retina", "100 500"), ("SemiBold", "600 900")].compactMap { name, weights in
        Bundle.main.url(forResource: "FiraCodeNerdFont-\(name)", withExtension: "woff2")
            .flatMap { try? Data(contentsOf: $0) }
            .map {
                "@font-face{font-family:\"\(family)\";font-weight:\(weights);"
                    + "src:url(\"data:font/woff2;base64,\($0.base64EncodedString())\")}"
            }
    }.joined()
}
