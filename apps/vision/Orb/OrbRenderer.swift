import CoreGraphics
import Foundation
import Metal

#if canImport(BBVision)
    // In the app's tests, which draw what the app has.
    @testable import BBVision
#endif

/// orb.json, as far as drawing needs it.
struct OrbSpec: Decodable {
    struct State: Decodable {
        let index: Int
        let title: String
        /// How long a loop takes, in seconds; 0 if it doesn't move.
        let loop: Double
        /// Where in its loop it says most, for a still.
        let still: Double
        let glow: Double
        let carPlayFPS: Double

        var frames: Int { max(1, Int((loop * carPlayFPS).rounded())) }
    }
    struct Ground: Decodable {
        /// How far it leans to day, from 0 to 1.
        let value: Double
    }
    /// From the app's icon to the orb and back.
    struct Ways: Decodable {
        struct Way: Decodable {
            let there: Double
            let back: Double
        }
        let meets: Way
        let opens: Way
        let givesWay: Double
        let calmFade: Double
    }
    /// What it does with a voice and with fingers.
    struct Play: Decodable {
        struct Ripple: Decodable { let ring, height: Double }
        struct Voice: Decodable {
            let steps: Int
            let travel, delay: Double
            let low, high: Ripple
        }
        struct Touch: Decodable {
            let most: Int
            let reach, depth, swing, damping, wave, speed, fades: Double
        }
        struct Spin: Decodable { let runsOn, most, home: Double }
        let voice: Voice
        let touch: Touch
        let spin: Spin
    }
    let states: [String: State]
    let colors: [String: String]
    let carPlayGround: Ground
    let ways: Ways
    let play: Play

    init(_ file: URL) throws {
        self = try JSONDecoder().decode(OrbSpec.self, from: Data(contentsOf: file))
    }

    /// What goes in front of orb.shader.
    var prelude: String {
        var lines = [
            "#include <metal_stdlib>", "using namespace metal;", "#define vec2 float2", "#define vec3 float3",
            "#define vec4 float4", "#define Picture texture2d<half>",
            "inline float3 pictureAt(Picture picture, float2 at) {",
            "    return float3(picture.sample(sampler(filter::linear, address::clamp_to_edge), at).rgb);", "}",
            "#define Life device const float *", "inline float lifeAt(Life life, int i) { return life[i]; }",
            "#define VOICE_STEPS \(play.voice.steps)", "#define TOUCHES \(play.touch.most)",
        ]
        for (name, state) in states.sorted(by: { $0.key < $1.key }) {
            lines.append("#define LOOP_\(name.uppercased()) \(max(state.loop, 1))")
            lines.append("#define GLOW_\(name.uppercased()) \(state.glow)")
        }
        for (name, code) in colors.sorted(by: { $0.key < $1.key }) {
            let hex = Int(code.dropFirst(), radix: 16) ?? 0
            let parts = [16, 8, 0].map { String(Double(hex >> $0 & 255) / 255) }
            lines.append("#define \(name) vec3(\(parts.joined(separator: ", ")))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// OrbTokens.h, the prelude for the app's own shader.
    var header: String { "// Written from orb.json by tools/orb.swift.\n#pragma once\n" + prelude }

    /// OrbState.swift, what the views know of the states.
    var swift: String {
        let sorted = states.sorted { $0.value.index < $1.value.index }
        func each(_ value: (State) -> String) -> String {
            sorted.map { "        case .\($0.key): \(value($0.value))\n" }.joined()
        }
        return """
            // Written from orb.json by tools/orb.swift.

            /// What the orb says. The same on every surface.
            enum OrbState: Int, CaseIterable, Sendable {
                case \(sorted.map(\.key).joined(separator: ", "))

                var title: String {
                    switch self {
            \(each { "\"\($0.title)\"" })        }
                }

                /// How long a loop takes, in seconds; 0 if it doesn't move.
                var loop: Double {
                    switch self {
            \(each { "\($0.loop)" })        }
                }

                /// Where in its loop it says most, for a still.
                var still: Double {
                    switch self {
            \(each { "\($0.still)" })        }
                }
            }

            /// How the app's icon becomes the orb, and the orb the icon again.
            enum OrbWay: Int, Sendable {
                /// Its two circles meet.
                case meets
                /// Its eye opens.
                case opens

                /// In seconds.
                var there: Double { self == .meets ? \(ways.meets.there) : \(ways.opens.there) }
                var back: Double { self == .meets ? \(ways.meets.back) : \(ways.opens.back) }

                /// How long the rest of the first takes once the talk is there.
                static let givesWay = \(ways.givesWay)
                /// How long the fade takes in its place, with Reduce Motion.
                static let calmFade = \(ways.calmFade)
            }

            /// How it shows a voice, and how it gives way under a finger and spins; see `orb.json`.
            enum OrbTimes {
                static let voiceSteps = \(play.voice.steps)
                static let voiceTravel = \(play.voice.travel)
                static let voiceDelay = \(play.voice.delay)
                /// How many steps a ring of a low voice and of a whistle has, and how high they are.
                static let lowRing = \(play.voice.low.ring), lowHeight = \(play.voice.low.height)
                static let highRing = \(play.voice.high.ring), highHeight = \(play.voice.high.height)

                static let touches = \(play.touch.most)
                static let reach = \(play.touch.reach)
                static let depth = \(play.touch.depth)
                static let swing = \(play.touch.swing), damping = \(play.touch.damping)
                static let wave = \(play.touch.wave), waveSpeed = \(play.touch.speed), waveFades = \(play.touch.fades)

                static let runsOn = \(play.spin.runsOn)
                static let mostSpin = \(play.spin.most)
                static let home = \(play.spin.home)
            }

            """
    }
}

/// One picture of the orb. Same layout as `Orb` in orb.shader.
struct OrbLook {
    var from: Float = 1
    var to: Float = 1
    var blend: Float = 0
    var time: Float = 0
    var day: Float = 0
    var fine: Float = 0.01
    var small: Float = 0
    var early = SIMD4<Float>()
    var late = SIMD4<Float>()
    var above = SIMD4<Float>()
    var below = SIMD4<Float>()
    var aboveBefore = SIMD4<Float>()
    var belowBefore = SIMD4<Float>()
    var melt: Float = 1
    /// From the app's icon, 0, to the drop, 1, and whether it opens rather than meets.
    var way: Float = 1
    var opens: Float = 0
    /// Whether it hears and feels: with `OrbLife`.
    var alive: Float = 0
    var spin = SIMD4<Float>(0, 0, 0, 1)
    /// The shader's own.
    var skin: Float = 0
    var slope = SIMD2<Float>()

    /// What the metal mirrors, and what it did before; nil for the icon's light.
    mutating func mirror(_ subject: OrbSubject?, after before: OrbSubject? = nil, melt: Double = 1) {
        (above, below) = (subject?.top ?? .zero, subject?.bottom ?? .zero)
        (aboveBefore, belowBefore) = (before?.top ?? .zero, before?.bottom ?? .zero)
        self.melt = Float(melt)
    }

    /// The level now and at the seven moments before.
    mutating func hear(_ level: (Double) -> Double, at time: Double, spacing: Double = 0.045) {
        for i in 0..<4 {
            early[i] = Float(level(time - Double(i) * spacing))
            late[i] = Float(level(time - Double(i + 4) * spacing))
        }
    }

    /// The level a loop has without anyone to hear. It closes with the loop.
    static func loopLevel(_ state: Int, loop: Double) -> (Double) -> Double {
        { time in
            guard state == 3 else { return 0.35 }
            let t = 2 * Double.pi * time / loop
            return 0.58 + 0.26 * sin(t) + 0.14 * sin(3 * t + 1)
        }
    }
}

/// Draws the orb into pictures, away from any view: CarPlay's frames, the watch's sheet,
/// stills for widgets. In a view the same shader runs as a colorEffect (OrbView.swift).
final class OrbRenderer {
    let spec: OrbSpec
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState
    /// How long the GPU took for the last one.
    private(set) var seconds = 0.0

    init(spec: OrbSpec, shader: String) throws {
        self.spec = spec
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw CocoaError(.featureUnsupported)
        }
        (self.device, self.queue) = (device, queue)
        let kernel = """

            kernel void draw(constant Orb &o [[buffer(0)]], constant float &zoom [[buffer(1)]],
                             device uchar4 *out [[buffer(2)]], constant uint &side [[buffer(3)]],
                             Life life [[buffer(4)]], Picture about [[texture(0)]],
                             uint2 at [[thread_position_in_grid]]) {
                float2 p = (float2(at) + 0.5) / float(side) * 2.0 - 1.0;
                float4 c = saturate(orb(o, float2(p.x, -p.y) / zoom, about, life));
                out[at.y * side + at.x] = uchar4(round(c * 255.0));
            }
            """
        let library = try device.makeLibrary(source: spec.prelude + shader + kernel, options: nil)
        guard let function = library.makeFunction(name: "draw") else { throw CocoaError(.featureUnsupported) }
        pipeline = try device.makeComputePipelineState(function: function)
    }

    private var about: (any MTLTexture)?

    /// The two pictures side by side, as from `OrbSubject.pair`.
    func hang(_ pictures: CGImage?) {
        about = nil
        let (width, height) = (pictures?.width ?? 2, pictures?.height ?? 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        if let pictures, let space = CGColorSpace(name: CGColorSpace.sRGB) {
            CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(pictures, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let look = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        about = device.makeTexture(descriptor: look)
        about?.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
    }

    /// - Parameter life: as from `OrbLife`, if it's alive.
    func picture(_ look: OrbLook, side: Int, zoom: Double = 1, life: [Float] = [0]) -> CGImage? {
        if about == nil { hang(nil) }
        var look = look
        var zoom = Float(zoom)
        var pixels = UInt32(side)
        look.fine = 2 / Float(side) / zoom
        guard let out = device.makeBuffer(length: side * side * 4, options: .storageModeShared),
            let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder()
        else { return nil }
        encoder.setComputePipelineState(pipeline)
        encoder.setBytes(&look, length: MemoryLayout<OrbLook>.stride, index: 0)
        encoder.setBytes(&zoom, length: 4, index: 1)
        encoder.setBuffer(out, offset: 0, index: 2)
        encoder.setBytes(&pixels, length: 4, index: 3)
        encoder.setBytes(life, length: life.count * 4, index: 4)
        encoder.setTexture(about, index: 0)
        encoder.dispatchThreads(
            MTLSize(width: side, height: side, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        seconds = buffer.gpuEndTime - buffer.gpuStartTime
        let data = Data(bytes: out.contents(), count: side * side * 4) as CFData
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: data) else {
            return nil
        }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// One frame of a state's loop, as CarPlay plays it.
    func frame(
        _ index: Int, of name: String, side: Int, day: Double, zoom: Double = 1, small: Double = 0,
        about subject: OrbSubject? = nil
    ) -> CGImage? {
        guard let state = spec.states[name] else { return nil }
        hang(OrbSubject.pair(nil, subject))
        var look = loopLook(state, at: state.loop * Double(index) / Double(state.frames), day, small)
        look.mirror(subject)
        return picture(look, side: side, zoom: zoom)
    }

    /// The one picture that says the state without moving.
    func still(
        _ name: String, side: Int, day: Double, zoom: Double = 1, small: Double = 0, about subject: OrbSubject? = nil
    ) -> CGImage? {
        guard let state = spec.states[name] else { return nil }
        hang(OrbSubject.pair(nil, subject))
        var look = loopLook(state, at: state.loop * state.still, day, small)
        look.mirror(subject)
        return picture(look, side: side, zoom: zoom)
    }

    private func loopLook(_ state: OrbSpec.State, at time: Double, _ day: Double, _ small: Double)
        -> OrbLook
    {
        var look = OrbLook()
        look.from = Float(state.index)
        look.to = look.from
        look.time = Float(time)
        look.day = Float(day)
        look.small = Float(small)
        look.hear(OrbLook.loopLevel(state.index, loop: max(state.loop, 1)), at: time)
        return look
    }
}
