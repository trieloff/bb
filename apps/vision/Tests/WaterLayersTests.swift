import CoreGraphics
import Foundation
import Testing

@testable import BBVision

private let day = 24.0 * 60

struct WaterLayersTests {
    private let now = 100 * day

    private func line(_ ago: Double, for time: Double = .infinity) -> Water.Line {
        Water.Line(opened: now - ago, closed: now - ago + time)
    }

    private func moments(_ layers: WaterLayers) -> [[UInt8]] {
        let bytes = [UInt8](layers.bytes)
        return stride(from: 0, to: bytes.count, by: WaterLayers.count).map {
            Array(bytes[$0..<($0 + WaterLayers.count)])
        }
    }

    @Test func laysWhatIsOpenLongestAtTheBottom() throws {
        let layers = try #require(WaterLayers([line(90 * day), line(2 * day), line(30)], at: now))
        let moments = moments(layers)
        #expect(moments.count == WaterLayers.moments)
        #expect(moments.first == [85, 85, 85, 85, 85, 85])
        #expect(moments.last == [255, 170, 170, 170, 85, 85])
    }

    /// What's open now is how many lines there are, on any scale.
    @Test func endsAsHighAsThereIsOpen() throws {
        let lines = (0..<3500).map { index -> Water.Line in
            let share = Double(index * 7919 % 3500) / 3500
            let time: Double = pow(10, Double(index * 31 % 40) / 10)
            return line(share * 9 * day, for: time)
        }
        let layers = try #require(WaterLayers(lines, at: now))
        let moments = moments(layers)
        #expect(layers.bytes.base64EncodedString().count == 512, "As small with thousands")
        #expect(moments.allSatisfy { $0 == $0.sorted(by: >) })
        let open = Double(lines.count { $0.isOpen(at: now) })
        let most = try #require(moments.map { $0[0] }.max())
        #expect(most == 255)
        let share = Double(try #require(moments.last)[0]) / 255
        // The highest moment is a mean, so it's no more than was open at its best.
        let counts = lines.map { line in lines.count { $0.isOpen(at: line.opened) } }
        let peak = Double(counts.max() ?? 0)
        #expect(open / share <= peak * 1.02 && open / share > peak * 0.8)
    }

    @Test func isThereOnlyIfThereWasWork() {
        #expect(WaterLayers([], at: now) == nil)
        #expect(WaterLayers([line(30 * day, for: day)], at: now) == nil)
        #expect(WaterLayers([line(-60)], at: now) == nil, "What's still to come")
        #expect(WaterLayers(bytes: nil) == nil && WaterLayers(bytes: Data()) == nil)
        #expect(WaterLayers(bytes: Data(repeating: 1, count: 383)) == nil)
    }

    @Test func keepsNowWithFewerMoments() throws {
        let layers = try #require(WaterLayers([line(90 * day), line(5)], at: now))
        for count in [17, 33, 64] {
            let levels = layers.levels(of: 0, in: count)
            #expect(levels.count == count && levels.last == 1)
            #expect(abs(levels[0] - 0.5) < 0.01)
        }
    }

    @Test func neverGoesBeyondItsValues() {
        let curve = WaterCurve([0, 0, 1, 1, 0.2, 0.9, 0])
        for step in 0...600 {
            let value = curve.value(at: Double(step) / 600)
            #expect(value >= -1e-9 && value <= 1 + 1e-9)
        }
        #expect(curve.value(at: 0) == 0 && curve.value(at: 0.5) == 1)
        #expect(WaterCurve([0.4]).value(at: 0.7) == 0.4)
        #expect(WaterCurve([]).value(at: 0.7) == 0)
    }

    /// The newest outside, all of it between the edges, and nothing where the week ends.
    @Test func goesOnceAround() throws {
        let layers = try #require(
            WaterLayers([line(90 * day), line(2 * day), line(3 * day, for: day), line(30)], at: now))
        let course = RingCourse(layers, inner: 20, outer: 30)
        for (outside, inside) in zip(course.radii, course.radii.dropFirst()) {
            #expect(zip(outside, inside).allSatisfy { $0 >= $1 - 1e-9 })
        }
        #expect(course.radii.joined().allSatisfy { $0 >= 20 - 1e-9 && $0 <= 30 + 1e-9 })
        #expect(abs((course.radii[0].max() ?? 0) - 30) < 1e-9)
        let band = course.band(of: 0, isAlone: false, around: CGPoint(x: 30, y: 30)).cgPath
        #expect(!band.contains(CGPoint(x: 30, y: 30)))
        #expect(!band.contains(CGPoint(x: 30, y: 5)), "The gap at the top")
    }
}
