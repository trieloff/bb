import SwiftUI
import Testing
import WidgetKit

@testable import BBVisionWatch

/// Draws what's on the face. The pictures are kept with the results.
@MainActor
struct FaceTests {
    private static let now = Date.now
    private static let line: [Double?] = [2, 5, 3, 8, 4, nil, nil, 9, 14, 7, 10, 6, 12, 9]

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
        _ attention: Attention?, readAt: Date = now, isOld: Bool = false
    ) -> WristWidgetEntry {
        let list = ["thr_harbor", "thr_pier", "thr_fern"].enumerated().map { place, id in
            (id, Self.line.map { $0.map { $0 / Double(place * 2 + 1) } })
        }
        let paces = attention?.paces(list, working: [], at: Self.now) ?? []
        return WristWidgetEntry(
            date: Self.now, attention: attention,
            pace: attention?.stops.first?.pace(among: paces, at: Self.now), paces: paces,
            readAt: readAt, isOld: isOld)
    }

    @Test func drawsTheFaceInEachState() throws {
        let states: [(String, WristWidgetEntry)] = [
            ("question", entry(try attention("question", waiting: 3))),
            ("stuck", entry(try attention("stuck"))),
            ("loose", entry(try attention("loose"))),
            ("calm", entry(try attention(nil))),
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
