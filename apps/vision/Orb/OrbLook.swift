import Foundation
import simd

#if os(iOS) && canImport(BBVision)
    // There only the tests have this file.
    @testable import BBVision
#endif

/// One picture of the orb. Same layout as `Orb` in orb.shader.
struct OrbLook: Equatable {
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
