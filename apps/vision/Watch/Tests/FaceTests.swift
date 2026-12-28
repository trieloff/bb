import SwiftUI
import Testing
import WidgetKit

@testable import BBVisionWatch

/// Draws what's on the face. The pictures are kept with the results.
@MainActor
struct FaceTests {
    private static let now = Date.now
    private static let day = 24.0 * 60
    /// Always the same week, most of it Harbor's.
    private static let water = Water(
        start: now - 30 * day * 60,
        lines: (0..<160).map { index in
            let opened = 30 * day - Double(index * 37 % 160) / 160 * 12 * day
            let closed = opened + pow(10, 1 + Double(index * 31 % 40) / 11)
            return Water.Line(
                opened: opened, closed: closed > 30 * day ? .infinity : closed, group: index % 5)
        }, groups: ["thr_harbor": [0, 1, 2], "thr_pier": [3], "thr_fern": [4]])

    private func attention(_ kind: String?, waiting: Int = 0) throws -> Attention {
        let entries: [[String: Any]] = ["a", "b"].compactMap { id in
            kind.map { kind in
                [
                    "id": id, "kind": kind, "threadId": "thr_\(id)", "projectId": "p", "title": "T",
                    "text": "Which teal for the dark theme?", "short": "Which teal?",
                    "coordinator": ["threadId": "thr_harbor", "title": "Harbor Coordinator"],
                    "since": (Self.now.timeIntervalSince1970 - 48 * 60) * 1000, "options": [],
                    "multiSelect": false, "allowsText": true, "waiting": waiting,
                    "source": ["type": "thread"],
                ]
            }
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "result": [
                "entries": entries, "held": [], "coordinators": ["total": 9, "working": 5],
            ]
        ])
        return try PluginAnswer.result(Attention.self, data)
    }

    private func entry(
        _ attention: Attention?, readAt: Date = now, isOld: Bool = false, isDry: Bool = false
    ) -> WristWidgetEntry {
        WristWidgetEntry(
            date: Self.now, attention: attention,
            water: attention == nil || isDry ? nil : WaterLayers(Self.water, at: Self.now),
            own: isDry
                ? nil
                : attention?.stops.first?.ownerID.flatMap {
                    WaterLayers(Self.water, of: $0, at: Self.now)
                },
            readAt: readAt, isOld: isOld)
    }

    @Test func drawsTheFaceInEachState() throws {
        let states: [(String, WristWidgetEntry)] = [
            ("question", entry(try attention("question", waiting: 3))),
            ("stuck", entry(try attention("stuck"))),
            ("loose", entry(try attention("loose"))),
            ("calm", entry(try attention(nil))),
            ("dry", entry(try attention("question"), isDry: true)),
            (
                "old",
                entry(try attention("question"), readAt: Self.now - 2 * 60 * 60, isOld: true)
            ),
            ("no-server", entry(nil)),
        ]
        for (name, entry) in states {
            let view = HStack(spacing: 14) {
                WideCard(entry: entry, drawsGround: true).padding(10).frame(width: 162, height: 80)
                    .clipShape(.rect(cornerRadius: 20))
                Round(entry: entry).frame(width: 48, height: 48).clipShape(.circle)
            }
            .padding(10)
            .background(.black)
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let picture = try #require(renderer.uiImage?.pngData())
            Attachment.record(picture, named: "face-\(name).png")
            let fonts = PrintedFonts(view)
            #expect(!fonts.names.isEmpty && fonts.others.isEmpty, "\(name): \(fonts.others)")
        }
    }
}
