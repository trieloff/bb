import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What a thread's row has for a picture.
@MainActor
struct ThreadPicturesTests {
    @Test func findsTheLastPictures() async throws {
        func view(_ path: String) -> String {
            """
            {"id":"\(path)","threadId":"thr_a","turnId":null,"sourceSeqStart":1,"sourceSeqEnd":1,
             "startedAt":1,"createdAt":1,"kind":"work","workKind":"image-view","path":"\(path)"}
            """
        }
        let engine = try TimelineEngine()
        #expect(
            try await engine.pictures(#"{"rows":[\#(view("/a.png")),\#(view("/b.png"))]}"#)
                == ["/b.png", "/a.png"])
        #expect(try await engine.pictures(#"{"rows":[]}"#).isEmpty)
    }

    @Test func hasLettersWhereThereIsNoPicture() {
        #expect(ThreadTile.letters(of: "Web shop") == "WS")
        #expect(ThreadTile.letters(of: "bb-lamps for all") == "BL")
        #expect(ThreadTile.letters(of: "Attic") == "A")
        #expect(ThreadTile.hue(of: "Attic") == ThreadTile.hue(of: "Attic"))
        #expect((0..<1).contains(ThreadTile.hue(of: "Web shop")))
    }
}
