// swiftc -O -parse-as-library OrbRenderer.swift tools/*.swift -o /tmp/…/orb
//   orb tokens .         writes OrbTokens.h and OrbState.swift from orb.json
//   orb frames . <dir>   writes CarPlay's frames as HEIC with alpha, 300 px
//   orb watch . <dir>    writes the watch's pictures (watch.swift)
//   orb check .          seams, steps, edges, sizes and times
import CoreGraphics
import Foundation
import ImageIO

@main
struct Tool {
    static func main() throws {
        let words = CommandLine.arguments
        let code = URL(fileURLWithPath: words[2])
        let spec = try OrbSpec(code.appending(path: "orb.json"))
        if words[1] == "tokens" {
            for (name, text) in ["OrbTokens.h": spec.header, "OrbState.swift": spec.swift] {
                try text.write(to: code.appending(path: name), atomically: true, encoding: .utf8)
            }
            return
        }
        let shader = try String(contentsOf: code.appending(path: "orb.shader"), encoding: .utf8)
        let renderer = try OrbRenderer(spec: spec, shader: shader)
        if words[1] == "watch" { return try watch(renderer, into: URL(fileURLWithPath: words[3])) }
        let ground = spec.carPlayGround.value
        let states = spec.states.sorted { $0.value.index < $1.value.index }
        if words[1] == "frames" {
            let folder = URL(fileURLWithPath: words[3])
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, state) in states where name != "over" {
                for index in 0..<state.frames {
                    let picture = renderer.frame(index, of: name, side: 300, day: ground)!
                    let file = folder.appending(path: String(format: "%@-%02d.heic", name, index))
                    let out = CGImageDestinationCreateWithURL(file as CFURL, "public.heic" as CFString, 1, nil)!
                    CGImageDestinationAddImage(
                        out, picture, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
                    CGImageDestinationFinalize(out)
                }
            }
            return
        }
        var all = 0
        for (name, state) in states {
            let frames = (0..<state.frames).map {
                bytes(renderer.frame($0, of: name, side: 300, day: ground)!)
            }
            all += name == "over" ? 0 : frames.count
            let steps = frames.indices.map { difference(frames[$0], frames[($0 + 1) % frames.count]) }
            let sizes = [(300, 1.0, 0.0), (168, 1.08, 0.5), (72, 1.2, 1.0), (48, 1.2, 1.0)]
            let edges = sizes.map { side, zoom, small in
                (0..<state.frames).map {
                    edge(bytes(renderer.frame($0, of: name, side: side, day: 0, zoom: zoom, small: small)!), side)
                }.max()!
            }
            _ = renderer.frame(0, of: name, side: 900, day: 0)
            print(
                name, frames.count, "frames; step to step", steps.dropLast().max().map { String(format: "%.1f", $0) } ?? "-",
                "seam", String(format: "%.1f", steps.last!), "; alpha at the edge of 255:", edges,
                "; GPU at 900 px", String(format: "%.2f ms", renderer.seconds * 1000))
        }
        print(all, "frames,", all * 300 * 300 * 4 / 1_000_000, "MB at 2x,", all * 450 * 450 * 4 / 1_000_000, "MB at 3x")
    }

    static func bytes(_ picture: CGImage) -> [UInt8] { Array(picture.dataProvider!.data! as Data) }

    static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var sum = 0
        for i in a.indices { sum += abs(Int(a[i]) - Int(b[i])) }
        return Double(sum) / Double(a.count)
    }

    static func edge(_ a: [UInt8], _ side: Int) -> Int {
        var most = 0
        for i in 0..<side {
            for (x, y) in [(i, 0), (i, side - 1), (0, i), (side - 1, i)] { most = max(most, Int(a[(y * side + x) * 4 + 3])) }
        }
        return most
    }
}
