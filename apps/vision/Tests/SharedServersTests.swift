import Foundation
import Testing

@testable import BBVision

/// Which of the servers bb connect shares are a thread's.
struct SharedServersTests {
    private func share(_ port: Int, on host: String = "studio", url: String? = nil) -> String {
        #"{"hostId":"\#(host)","hostName":"A","port":\#(port),"createdAt":1,"url":"\#(url ?? "https://\(host)--\(port).example.com")"}"#
    }

    private func servers(_ shares: String...) throws -> [SharedServer] {
        try SharedServer.listed(
            in: Data(#"{"ok":true,"result":[\#(shares.joined(separator: ","))]}"#.utf8))
    }

    private func answer(_ text: String, isLive: Bool = false) throws -> TimelineRow {
        try row(
            #"""
            {"kind":"answer","id":"a","startedAt":1,"text":"\#(text)",
             "attachments":{"images":[],"files":[]},"isLive":\#(isLive),"messageSeq":1,"seqEnd":1}
            """#)
    }

    private func command(_ line: String) throws -> TimelineRow {
        try row(
            #"""
            {"kind":"run","id":"r","startedAt":1,"isLive":false,"pictures":[],"calls":[
             {"id":"c","title":"\#(line)","isCommand":true,"glyph":"terminal","state":"done",
              "startedAt":1,"added":0,"removed":0,"hasContent":true,"version":"1"}]}
            """#)
    }

    private func row(_ json: String) throws -> TimelineRow {
        try JSONDecoder().decode(TimelineRow.self, from: Data(json.utf8))
    }

    @Test func takesThoseItsAnswersLeadTo() throws {
        let all = try servers(share(4631), share(463), share(4631, on: "air"))
        let traces = ServerTraces(try answer("**[Open it](https://studio--4631.example.com/a?b=1)**"))
        #expect(traces.servers(among: all, on: nil).map(\.address) == ["studio--4631.example.com"])
    }

    @Test func takesThoseItExposedOnItsOwnMachine() throws {
        let all = try servers(share(8000, on: "air"), share(8000), share(3000), share(80))
        var traces = ServerTraces(
            try command("cd app; bb connect expose 8000; bb connect expose 3000 --json"))
        traces.add(ServerTraces(try command("bb connect unexpose 80")))
        #expect(traces.servers(among: all, on: "studio").map(\.port) == [3000, 8000])
        #expect(traces.servers(among: all, on: nil).isEmpty)
    }

    @Test func waitsForTheEndOfAnAnswer() throws {
        #expect(ServerTraces(try answer("See https://studio--46", isLive: true)).isEmpty)
    }

    @Test func leavesOutWhatHasNoAddress() throws {
        #expect(try servers(share(1, url: ""), share(2)).map(\.port) == [2])
    }
}
