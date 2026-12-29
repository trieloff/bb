import SwiftUI
import Testing
import WebKit

@testable import BBVision

@MainActor
struct CodeFontTests {
    @Test(arguments: CodeFont.allCases) func isInTheApp(face: CodeFont) throws {
        let font = try #require(UIFont(name: face.rawValue, size: 100))
        #expect(font.familyName.hasPrefix("FiraCode Nerd Font"))
        func width(_ text: String) -> Double {
            NSAttributedString(string: text, attributes: [.font: font]).size().width
        }
        #expect(abs(width("iiii") - width("MMMM")) < 0.1)
        // What prompts have before the name of a branch.
        var sign: [UniChar] = [0xE0A0]
        var glyph: [CGGlyph] = [0]
        #expect(CTFontGetGlyphsForCharacters(font as CTFont, &sign, &glyph, 1) && glyph[0] != 0)
    }

    /// They run in processes of their own, and have to bring it along.
    @Test func isInTheWidgets() throws {
        let folder = try #require(Bundle.main.builtInPlugInsURL)
        let widgets = try #require(Bundle(url: folder.appending(path: "BBVisionWidgets.appex")))
        let files = try #require(widgets.object(forInfoDictionaryKey: "UIAppFonts") as? [String])
        #expect(files.count == CodeFont.allCases.count)
        for file in files { #expect(widgets.url(forResource: file, withExtension: nil) != nil, "\(file)") }
    }

    @Test func isAsLargeAsTheTextAroundIt() {
        #expect(CodeFont.size(.body) == 17 && CodeFont.size(.footnote) == 13)
    }

    /// A page draws in a process of its own.
    @Test func isInPages() async throws {
        let page = WKWebView(frame: .init(x: 0, y: 0, width: 300, height: 300))
        page.loadHTMLString(
            """
            <style>\(PageFont.css) span { font: 40px "\(PageFont.family)", serif }</style>
            <span>iiiiiiii</span><br><span>MMMMMMMM</span><br><b><span style="font-weight:600">iiiiiiii</span></b>
            """, baseURL: nil)
        let read = "Array.from(document.querySelectorAll('span'), e => e.getBoundingClientRect().width)"
        var widths: [Double] = []
        for _ in 0..<300 where widths.count < 3 {
            try await Task.sleep(for: .milliseconds(100))
            widths = try await page.evaluateJavaScript(read) as? [Double] ?? []
        }
        try #require(widths.count == 3)
        // The page drew with another font until it had read this one.
        _ = try await page.callAsyncJavaScript("await document.fonts.ready", contentWorld: .page)
        widths = try await page.evaluateJavaScript(read) as? [Double] ?? []
        try #require(widths.count == 3)
        #expect(abs(widths[0] - widths[1]) < 1 && abs(widths[0] - widths[2]) < 1, "\(widths)")
        #expect(abs(widths[0] - 8 * 40 * 0.6154) < 2, "\(widths)")
    }
}
