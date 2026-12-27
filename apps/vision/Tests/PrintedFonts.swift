import SwiftUI

/// The fonts a view is really set in, read from a page it's printed on: where one that's
/// asked for isn't there, the system takes another without a word.
@MainActor
struct PrintedFonts {
    let names: Set<String>

    init(_ view: some View) {
        let data = NSMutableData()
        ImageRenderer(content: view).render { size, draw in
            var page = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data),
                let context = CGContext(consumer: consumer, mediaBox: &page, nil)
            else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        // As in "/BaseFont /AAAAAB+.SFUI-Semibold /FontDescriptor".
        let parts = String(decoding: data as Data, as: UTF8.self).components(separatedBy: "/BaseFont /")
        names = Set(
            parts.dropFirst().compactMap { part in
                part.prefix { !$0.isWhitespace && $0 != "/" && $0 != ">" }.split(separator: "+").last
                    .map(String.init)
            })
    }

    /// All but San Francisco as the system sets it, which is neither rounded nor for code.
    var others: Set<String> {
        names.filter { !$0.hasPrefix(".SF") || $0.contains("Mono") || $0.contains("Rounded") }
    }
}
