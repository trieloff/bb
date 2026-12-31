// swiftc -O -parse-as-library Orb[LPRS]*.swift tools/*.swift -o /tmp/…/orb
//   orb tokens .         writes OrbTokens.h and OrbState.swift from orb.json
//   orb frames . <dir>   writes CarPlay's frames as HEIC with alpha, 300 px
//   orb watch . <dir>    writes the watch's pictures (watch.swift)
//   orb sign . <dir>     writes the sign of the button to talk (sign.swift)
//   orb sound . <file>   writes what a touch sounds like: light, middling and hard, twice each
//   orb song . <file>    writes what a talk sounds like that connects for 4 s, and then one can speak
//   orb maps . <dir>     writes what OrbPaint needs to put a subject into those frames without the GPU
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
        if words[1] == "sound" {
            let pause = [Double](repeating: 0, count: Int(0.45 * OrbSound.rate))
            let all = [(0.1, 0.2), (0.5, 0.5), (0.95, 0.8), (0.1, 0.9), (0.5, 0.1), (0.95, 0.4)].flatMap {
                OrbSound.samples(strength: $0.0, chance: ($0.1, 1 - $0.1)) + pause
            }
            return try OrbSound.wave(all).write(to: URL(fileURLWithPath: words[3]))
        }
        if words[1] == "song" {
            let tape = OrbSongTape()
            tape.load(hum: OrbSong.own.hum(), tone: OrbSong.own.tone())
            func played(_ seconds: Double) -> [Double] {
                var out = [Float](repeating: 0, count: Int(seconds * OrbSong.rate))
                out.withUnsafeMutableBufferPointer { tape.play(into: $0) }
                return out.map(Double.init)
            }
            tape.hum()
            let first = played(4)
            tape.ring()
            return try OrbSound.wave(first + played(OrbSong.toneLength + 0.4), rate: OrbSong.rate)
                .write(to: URL(fileURLWithPath: words[3]))
        }
        let shader = try String(contentsOf: code.appending(path: "orb.shader"), encoding: .utf8)
        let renderer = try OrbRenderer(spec: spec, shader: shader)
        if words[1] == "watch" { return try watch(renderer, into: URL(fileURLWithPath: words[3])) }
        if words[1] == "sign" { return try sign(renderer, into: URL(fileURLWithPath: words[3])) }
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
        if words[1] == "maps" {
            let folder = URL(fileURLWithPath: words[3])
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, state) in states where state.loop > 0 {
                for index in 0..<state.frames {
                    try write(
                        map(renderer, name, index, ground),
                        to: folder.appending(path: String(format: "%@-%02d.heic", name, index)))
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

    static func write(_ picture: CGImage, to file: URL) throws {
        guard let out = CGImageDestinationCreateWithURL(file as CFURL, "public.heic" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(out, picture, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The metal's colour is a sum: so much of the colour above, so much of the one below, so
    /// much white, and so much of one place of the picture. Drawn with a pure red above, a pure
    /// green below and a picture that says where it is, the shader tells all of these itself.
    static func map(_ renderer: OrbRenderer, _ name: String, _ index: Int, _ day: Double) -> CGImage {
        let side = 300
        func plain(_ colour: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
            let n = OrbSubject.side
            var pixels = [UInt8]()
            for y in 0..<n { for x in 0..<n { let c = colour(x, y); pixels += [c.0, c.1, c.2, 255] } }
            return OrbPaint.image(pixels, side: n)!
        }
        let black = OrbSubject(above: [1, 0, 0], below: [0, 1, 0], picture: plain { _, _ in (0, 0, 0) })
        let scale = 255 / Double(OrbSubject.side)
        let ramp = OrbSubject(
            above: .zero, below: .zero,
            picture: plain { x, y in (UInt8((Double(x) + 0.5) * scale), UInt8((Double(y) + 0.5) * scale), 255) })
        let light = bytes(renderer.frame(index, of: name, side: side, day: day, about: black)!)
        let seen = bytes(renderer.frame(index, of: name, side: side, day: day, about: ramp)!)
        var parts = [[UInt8]](repeating: .init(repeating: 0, count: side * side), count: OrbPaint.parts)
        for i in 0..<side * side {
            let k = i * 4
            let white = Int(light[k + 2])
            let share = Int(seen[k + 2]) - white
            parts[0][i] = UInt8(max(0, Int(light[k]) - white))
            parts[1][i] = UInt8(max(0, Int(light[k + 1]) - white))
            parts[2][i] = UInt8(white)
            parts[3][i] = light[k + 3]
            parts[4][i] = UInt8(max(0, share))
            for part in 0..<2 {
                parts[5 + part][i] = share < 2 ? 128 : UInt8(min(255, max(0, (Int(seen[k + part]) - white) * 255 / share)))
            }
        }
        // One below the other and grey, as a picture's colours are kept more coarsely than its light.
        return CGImage(
            width: side, height: side * parts.count, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
            space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: [],
            provider: CGDataProvider(data: Data(parts.joined()) as CFData)!, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent)!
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
