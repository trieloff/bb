import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// Draws the widget in all its states. With TEST_RUNNER_BB_PICTURES set to a folder on
/// this Mac, the pictures are kept there.
///
/// It takes the main thread for half a minute on GitHub's Mac, so others get a turn in between.
@MainActor
@Suite(.serialized)
struct OneCardPictureTests {
    private typealias Stage = OneCardStage
    private static let now = OneCardStage.now

    private static var states: [(name: String, entry: OneCardEntry)] {
        func face(_ memory: OneCardMemory, only id: String? = nil) -> OneCardEntry {
            // The water is there for Waterline; Up next has it only without a line of time.
            OneCardPlan(memory, only: id, at: now, isWaterline: true).entries[0]
        }
        func bare(_ face: OneCardFace) -> OneCardEntry { .init(date: now, face: face) }
        let numbers = Stage.allNumbers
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
        func one(_ entry: String) -> OneCardEntry { face(Stage(entries: [entry], numbers: numbers).read(next: Stage.next())) }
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
            ("question", face(Stage(entries: [teal, guide] + loose, numbers: numbers).read(next: Stage.next()))),
            ("question-older", face(Stage(entries: [teal, guide] + loose).read())),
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
            ("loose", face(Stage(entries: loose, numbers: numbers).read(next: Stage.next()))),
            ("loose-one", one(loose[1])),
            ("loose-short", face(Stage(entries: short).read())),
            ("ticked", face(ticked.read())),
            ("sent", face(sent.read())),
            ("trouble", bare(
                .trouble(.init(name: "Harbor", words: "Not sent", reason: "No connection", at: now)))),
            ("next", face(Stage(numbers: numbers).read(next: Stage.next()))),
            ("next-tomorrow", face(Stage(numbers: numbers).read(next: Stage.next(in: 18.5 * 60, runs: 2)))),
            ("next-sunday", face(Stage(numbers: numbers).read(next: Stage.next(in: 4 * 24 * 60, runs: 0)))),
            ("calm", face(Stage(numbers: numbers).read())),
            ("calm-dry", face(Stage().read(hasWork: false))),
            ("calm-one", face(Stage().read(), only: "fern")),
            ("silent", bare(.silent(since: Stage.at(-70)))),
            ("no-server", bare(.needs(.server))), ("signed-out", bare(.needs(.signIn))),
            ("no-plugin", bare(.needs(.plugin))),
        ]
    }

    private static let sizes: [(name: String, size: OneCardBody.Size, points: CGSize)] = [
        ("small", .small, CGSize(width: 158, height: 158)), ("medium", .medium, CGSize(width: 338, height: 158)),
        ("large", .large, CGSize(width: 338, height: 354)),
    ]

    @Test func drawsEveryState() async throws {
        for (entryName, entry) in Self.states {
            for (sizeName, size, points) in Self.sizes {
                await Task.yield()
                let name = "\(entryName)-\(sizeName)"
                for scheme in [ColorScheme.light, .dark] {
                    try draw(entry, size, points, scheme, "\(name)-\(scheme == .dark ? "dark" : "light")")
                }
                try draw(entry, size, points, .dark, "\(name)-tinted", look: .tinted)
                if Self.waterStates.contains(entryName) {
                    try drawWater(entry, size, points, "waterline-\(name)")
                }
                try draw(entry, size, points, .light, "\(name)-xxl", type: .xxLarge)
                #if os(visionOS)
                    try draw(entry, size, points, .light, "\(name)-afar", reach: .afar)
                #endif
                if size == .small { try draw(entry, size, points, .dark, "\(name)-anyone", reach: .anyone) }
            }
        }
    }

    /// A command is code.
    @Test func isSetInSanFrancisco() async {
        for (name, entry) in Self.states {
            for (_, size, points) in Self.sizes {
                await Task.yield()
                let fonts = PrintedFonts(
                    OneCardBody(entry: entry, size: size).frame(width: points.width, height: points.height))
                #expect(!fonts.names.isEmpty, "\(name)")
                let code = name.hasPrefix("approval") ? [CodeFont.plain.rawValue] : []
                #expect(fonts.others.isSubset(of: code), "\(name): \(fonts.others)")
            }
        }
    }

    /// The smallest iPhone's widgets are ten points lower than the design's. Apple Vision
    /// Pro has one size for all, and slightly larger letters.
    #if os(visionOS)
        private static let least: [(size: OneCardBody.Size, width: Double, height: Double)] = [
            (.small, 158, 158), (.medium, 338, 158), (.large, 338, 354),
        ]
    #else
        private static let least: [(size: OneCardBody.Size, width: Double, height: Double)] = [
            (.small, 148, 148), (.medium, 321, 148), (.large, 321, 324),
        ]
    #endif

    /// Wherever the Mac is, with "1:22 PM" and with "13:22".
    @Test(arguments: [DynamicTypeSize.xSmall, .large, .xxLarge, .xxxLarge], ["en_US", "en_GB"])
    func fitsWhereThereIsLeastRoom(_ type: DynamicTypeSize, region: String) async {
        for (name, entry) in Self.states {
            for (size, width, height) in Self.least {
                await Task.yield()
                let view = OneCardBody(entry: entry, size: size)
                    .dynamicTypeSize(type)
                    .environment(\.locale, Locale(identifier: region))
                let host = UIHostingController(rootView: view)
                host.safeAreaRegions = []
                let needed = host.sizeThatFits(in: CGSize(width: width, height: 1)).height
                #expect(needed <= height, "\(name) needs \(needed) at \(width) in \(region)")
                let water = UIHostingController(
                    rootView: WaterlineBody(entry: entry, size: size).dynamicTypeSize(type)
                        .environment(\.locale, Locale(identifier: region)))
                water.safeAreaRegions = []
                let waterNeeds = water.sizeThatFits(in: CGSize(width: width, height: 1)).height
                #expect(waterNeeds <= height, "Waterline with \(name) needs \(waterNeeds) at \(width)")
            }
        }
    }

    /// Where Waterline shows something else.
    private static let waterStates = ["stuck", "next", "question-late", "question-older"]

    private func drawWater(
        _ entry: OneCardEntry, _ size: OneCardBody.Size, _ points: CGSize, _ name: String
    ) throws {
        for (scheme, look, end) in [
            (ColorScheme.light, OneCardBody.Look.colored, "light"), (.dark, .colored, "dark"), (.dark, .tinted, "tinted"),
        ] {
            try save(WaterlineBody(entry: entry, size: size, look: look), points, scheme, "\(name)-\(end)", look: look)
        }
    }

    private func draw(
        _ entry: OneCardEntry, _ size: OneCardBody.Size, _ points: CGSize, _ scheme: ColorScheme, _ name: String,
        look: OneCardBody.Look = .colored, reach: OneCardBody.Reach = .near,
        type: DynamicTypeSize = .large
    ) throws {
        try save(
            OneCardBody(entry: entry, size: size, look: look, reach: reach), points, scheme, name, look: look,
            reach: reach, type: type)
    }

    private func save(
        _ card: some View, _ points: CGSize, _ scheme: ColorScheme, _ name: String, look: OneCardBody.Look,
        reach: OneCardBody.Reach = .near, type: DynamicTypeSize = .large
    ) throws {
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
        .frame(width: points.width, height: points.height)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, type)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let picture = try #require(renderer.uiImage, "\(name) can't be drawn")
        #expect(picture.size == points)
        guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
        let url = URL(filePath: folder).appending(path: "\(name).png")
        try #require(picture.pngData()).write(to: url)
    }
}
