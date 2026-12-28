import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// Draws the widget in all its states. With TEST_RUNNER_BB_PICTURES set to a folder on
/// this Mac, the pictures are kept there.
@MainActor
struct OneCardPictureTests {
    private typealias Stage = OneCardStage
    private static let now = OneCardStage.now

    private static var states: [(name: String, face: OneCardFace)] {
        func face(_ memory: OneCardMemory, only id: String? = nil) -> OneCardFace {
            OneCardPlan(memory, only: id, at: now).entries[0].face
        }
        let teal = Stage.entry(
            "q", "question", text: "Which teal should the dark theme use?", short: "Which teal?",
            options: ["Lagoon #1FA2C9", "Teal #12A594", "Pine #1D7F56"], recommended: "Teal #12A594",
            waiting: 3)
        let guide = Stage.entry(
            "r", "ready", of: "Lantern", text: "Publish the new guide for beginners")
        let loose = [
            Stage.entry("l1", "loose", text: "Look at the chart labels by eye"),
            Stage.entry("l2", "loose", text: "Tell the support team about the new fees"),
            Stage.entry("l3", "loose", text: "Take the old handbook off the shelf"),
        ]
        let short = ["Water the plants", "Call Ada", "Renew the pass", "Pack", "Sweep"].enumerated()
            .map { Stage.entry("m\($0)", "loose", text: $1) }
        var ticked = Stage(entries: [loose[0], loose[2]])
        ticked.held = [Stage.answer("t", to: "l2", of: "Harbor", seconds: 4)]
        ticked.memory.given = [
            .init(
                answerID: "t", entryID: "l2", threadID: "harbor", name: "Harbor", words: "Done",
                sendsAt: now + 4, at: now,
                thing: Stage(entries: [loose[1]]).read().attention?.entries.first.map { .init($0) })
        ]
        func one(_ entry: String) -> OneCardFace { face(Stage(entries: [entry]).read()) }
        var sent = Stage(entries: [guide] + loose)
        sent.held = [Stage.answer("h", to: "q", of: "Harbor", seconds: 4)]
        sent.memory.given = [
            .init(
                answerID: "h", entryID: "q", threadID: "harbor", name: "Harbor", words: "Teal sent",
                sendsAt: now + 4, at: now)
        ]
        var late = Stage(entries: [teal, guide]).read(-20)
        late.fail(URLError(.timedOut))
        return [
            ("question", face(Stage(entries: [teal, guide] + loose).read())),
            ("question-late", face(late)),
            ("question-long", one(
                Stage.entry(
                    "q", "question", of: "Lighthouse Documentation",
                    text: "Should the export keep the old column names for customers who load it into their own reports every night?",
                    short: "Keep the old column names?",
                    options: ["Keep them for a year", "Rename them now", "Offer both"],
                    recommended: "Keep them for a year"))),
            ("question-unsure", one(
                Stage.entry(
                    "q", "question", text: "What about the old column names?",
                    options: ["Keep them for a year", "Rename them now", "Offer both of them"]))),
            ("question-open", one(Stage.entry("q", "question", text: "What should the release be called?"))),
            ("question-several", one(
                Stage.entry(
                    "q", "question", of: "Falcon", text: "When does release 3.2 go out?",
                    more: #","questions":["#
                        + ["a", "b", "c"].map {
                            #"{"id":"\#($0)","prompt":"?","multiSelect":false,"allowFreeText":true,"options":[]}"#
                        }.joined(separator: ",") + "]"))),
            ("secret", one(Stage.entry("k", "secret", of: "Cedar", text: "Lets the shop take test payments."))),
            ("approval", one(
                Stage.entry(
                    "a", "approval", of: "Fern", text: "Run this command?",
                    detail: "node scripts/warm-cache.mjs --packages editor",
                    options: ["allow", "allowAlways", "deny"]))),
            ("approval-long", one(
                Stage.entry(
                    "a", "approval", of: "Fern", text: "Run this command?",
                    detail: "rm -rf build/cache\nnode scripts/warm-cache.mjs", options: ["allow", "deny"]))),
            ("plan", one(
                Stage.entry(
                    "p", "plan", of: "Quill", text: "Split the editor into two packages",
                    options: ["allow", "deny"]))),
            ("ready", one(guide)),
            ("stuck", face(
                Stage(
                    entries: [
                        Stage.entry(
                            "s", "stuck", of: "Orchard", text: "Main fails, 4 workers have stopped",
                            short: "Main fails", minutes: -48), teal,
                    ]).read())),
            ("failed", one(Stage.entry("f", "failed", of: "Tide", text: "The usage limit is reached"))),
            ("loose", face(Stage(entries: loose).read())),
            ("loose-one", one(loose[1])),
            ("loose-short", face(Stage(entries: short).read())),
            ("ticked", face(ticked.read())),
            ("sent", face(sent.read())),
            ("trouble", .trouble(
                .init(name: "Harbor", words: "Not sent", reason: "No connection", at: now))),
            ("calm", face(Stage().read())),
            ("calm-dry", face(Stage().read(hasWork: false))),
            ("calm-one", face(Stage().read(), only: "fern")),
            ("silent", .silent(since: Stage.at(-70))),
            ("no-server", .needs(.server)), ("signed-out", .needs(.signIn)),
            ("no-plugin", .needs(.plugin)),
        ]
    }

    private static let small = CGSize(width: 158, height: 158)
    private static let medium = CGSize(width: 338, height: 158)

    @Test func drawsEveryState() throws {
        for (name, face) in Self.states {
            for size in [Self.small, Self.medium] {
                let isSmall = size == Self.small
                let where_ = "\(name)-\(isSmall ? "small" : "medium")"
                for scheme in [ColorScheme.light, .dark] {
                    try draw(face, size, scheme, "\(where_)-\(scheme == .dark ? "dark" : "light")")
                }
                try draw(face, size, .dark, "\(where_)-tinted", look: .tinted)
                try draw(face, size, .light, "\(where_)-large", type: .xxLarge)
                #if os(visionOS)
                    try draw(face, size, .light, "\(where_)-afar", reach: .afar)
                #endif
                if isSmall { try draw(face, size, .dark, "\(where_)-anyone", reach: .anyone) }
            }
        }
    }

    /// A command is code.
    @Test func isSetInSanFrancisco() {
        for (name, face) in Self.states {
            for size in [Self.small, Self.medium] {
                let isSmall = size == Self.small
                let fonts = PrintedFonts(
                    OneCardBody(entry: .init(date: Self.now, face: face), isSmall: isSmall)
                        .frame(width: size.width, height: size.height))
                #expect(!fonts.names.isEmpty, "\(name)")
                let code = name.hasPrefix("approval") ? [CodeFont.plain.rawValue] : []
                #expect(fonts.others.isSubset(of: code), "\(name): \(fonts.others)")
            }
        }
    }

    /// The smallest iPhone's widgets are ten points lower than the design's. Apple Vision
    /// Pro has one size for all, and slightly larger letters.
    #if os(visionOS)
        private static let least = (small: 158.0, medium: 338.0, height: 158.0)
    #else
        private static let least = (small: 148.0, medium: 321.0, height: 148.0)
    #endif

    /// Wherever the Mac is, with "1:22 PM" and with "13:22".
    @Test(arguments: [DynamicTypeSize.xSmall, .large, .xxLarge, .xxxLarge], ["en_US", "en_GB"])
    func fitsWhereThereIsLeastRoom(_ type: DynamicTypeSize, region: String) {
        for (name, face) in Self.states {
            for (width, isSmall) in [(Self.least.small, true), (Self.least.medium, false)] {
                let view = OneCardBody(entry: .init(date: Self.now, face: face), isSmall: isSmall)
                    .dynamicTypeSize(type)
                    .environment(\.locale, Locale(identifier: region))
                let host = UIHostingController(rootView: view)
                host.safeAreaRegions = []
                let needed = host.sizeThatFits(in: CGSize(width: width, height: 1)).height
                #expect(needed <= Self.least.height, "\(name) needs \(needed) at \(width) in \(region)")
            }
        }
    }

    private func draw(
        _ face: OneCardFace, _ size: CGSize, _ scheme: ColorScheme, _ name: String,
        look: OneCardBody.Look = .colored, reach: OneCardBody.Reach = .near,
        type: DynamicTypeSize = .large
    ) throws {
        let card = OneCardBody(
            entry: .init(date: Self.now, face: face), isSmall: size == Self.small, look: look,
            reach: reach)
        let view = ZStack {
            if look == .tinted {
                // As the system does: only how opaque a thing is counts.
                Color(hex: 0x3D4A5C)
                Color.white.mask { card }
            } else if reach == .anyone {
                Color.black
                card
            } else {
                Rectangle().fill(OneCardFace.ground)
                card
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, type)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let picture = try #require(renderer.uiImage, "\(name) can't be drawn")
        #expect(picture.size == size)
        guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
        let url = URL(filePath: folder).appending(path: "\(name).png")
        try #require(picture.pngData()).write(to: url)
    }
}
