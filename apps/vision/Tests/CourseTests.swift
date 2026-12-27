import SwiftUI
import Testing

@testable import BBVision

struct CourseTests {
    private let size = CGSize(width: 130, height: 100)

    private func course(_ hours: [Double?], _ state: Pace.State = .resting) -> Course {
        Course(Pace(id: "p", hours: hours, state: state), in: size)
    }

    @Test func leavesDaysWithoutAValueToDots() {
        let course = course([1, 2, nil, nil, 10, nil, nil, 4, 4, nil, nil])
        #expect(course.parts(.known).map(\.boundingRect.minX) == [0, 91])
        #expect(course.parts(.between).map(\.boundingRect.minX) == [13])
        #expect(course.parts(.between).map(\.boundingRect.maxX) == [91])
        #expect(course.loneDays.map(\.x) == [52])
        #expect(course.loneDays[0].y < course.height(at: 0), "Higher means things take longer")
        let dots = course.dots(every: 6)
        #expect(dots.allSatisfy { $0.x > 13 && !(91...104).contains($0.x) })
        #expect(dots.last?.x == 130, "Up to the edge")
        #expect(dots.allSatisfy { abs(course.height(at: $0.x) - $0.y) < 0.5 }, "On the line")
    }

    @Test func setsDotsAsFarFromEachOtherWhereItIsSteep() {
        let dots = course([0.1, nil, 100] + Array(repeating: nil, count: 8)).dots(every: 6)
        let steps = zip(dots, dots.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        // Where the one day known has a dot of its own there's twice the way.
        #expect(steps.filter { !(4.5...7.5).contains($0) }.count <= 1)
    }

    @Test func partsTheWholeSizeInTwo() {
        for state in [Pace.State.resting, .waiting(.stuck)] {
            let course = course([nil, 1, 90, nil, 2, nil], state)
            for x in stride(from: 1.0, to: 130, by: 8) {
                let line = course.height(at: x)
                for (y, isAbove) in [(line - 2, true), (line + 2, false)] {
                    #expect(course.above.contains(CGPoint(x: x, y: y)) == isAbove)
                    #expect(course.below.contains(CGPoint(x: x, y: y)) != isAbove)
                }
            }
        }
    }

    @Test func endsWhereItStoodStill() {
        let still = course([1, 2, 3], .waiting(.stuck))
        #expect(still.today < 130 && abs(still.line.boundingRect.maxX - still.today) < 0.01)
        #expect(abs(still.height(at: 130) - still.end.y) < 0.01)
        #expect(course([1, 2, 3], .working).today == 130)
    }

    @Test func hasNothingToDrawWithoutADay() {
        let empty = course([nil, nil, nil], .working)
        #expect(empty.isEmpty && empty.below.isEmpty && empty.line.isEmpty && empty.dots(every: 5).isEmpty)
        #expect(empty.quietDays.count == 14)
        #expect(empty.quietDays.allSatisfy { CGRect(origin: .zero, size: size).contains($0) })
        for size in [CGSize.zero, CGSize(width: 1, height: 1), CGSize(width: Double.infinity, height: 9)] {
            let odd = Course(Pace(id: "p", hours: [1, 2], state: .working), in: size)
            #expect(odd.workPlace == nil && odd.quietDays.isEmpty)
        }
    }

    @Test func endsInTheDotWhileItWorks() throws {
        for hours in [[3, 9, nil, 40], [40, 2, 1], [1, 9, nil, nil]] as [[Double?]] {
            let pace = Pace(id: "p", hours: hours, state: .working)
            let course = Course(pace, in: size, endsAtWork: true)
            let dot = try #require(course.workPlace)
            #expect(abs(course.end.x - dot.x) < 0.01 && abs(course.end.y - dot.y) < 0.01)
            #expect(course.line.boundingRect.maxX < dot.x + 0.01)
            #expect(course.dots(every: 5).allSatisfy { $0.x < dot.x + 0.01 })
            // The two depths still part up to the edge, and level.
            #expect(abs(course.below.boundingRect.maxX - size.width) < 0.01)
            #expect(abs(course.height(at: size.width) - course.end.y) < 0.01)
        }
        let atRest = Course(Pace(id: "p", hours: [1, 2]), in: size, endsAtWork: true)
        #expect(abs(atRest.today - size.width) < 0.01)
    }

    @Test func knowsWhereASignLiesOnIt() throws {
        let level = course([3, 3, 3])
        let place = CGRect(x: 50, y: level.end.y, width: 10, height: 0)
        let near = try #require(level.stretch(near: place, within: 6))
        #expect(abs(near.lowerBound - 44) <= 1 && abs(near.upperBound - 66) <= 1)
        #expect(level.stretch(near: place.offsetBy(dx: 0, dy: 7), within: 6) == nil)
        #expect(course([nil, nil]).stretch(near: place, within: 6) == nil)
    }

    @Test func keepsTheDotWhileItWorksWhole() throws {
        for hours in [0.01, 1, 5000] {
            let place = try #require(course([hours, hours], .working).workPlace)
            #expect(CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8).contains(place))
        }
    }
}

#if os(iOS)
    @MainActor
    struct CoursePictureTests {
        /// Draws the line in all its states, for a person to look at in the folder `BB_PICTURES`.
        @Test func drawsTheLineInEveryState() throws {
            let days: [[Double?]] = [
                [2, 3, 1, 8, 40, 90, 20, 4, 2, 1, 0.5, 0.7, 0.4, 0.3],
                [nil, nil, 9, nil, nil, nil, 30, 28, 40, nil, nil, 2, nil, nil],
                [9, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 170, nil],
                Array(repeating: 0.1, count: 14), Array(repeating: nil, count: 14),
            ]
            for scheme in [ColorScheme.light, .dark] {
                let view = Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(days.indices, id: \.self) { row in
                        GridRow {
                            ForEach([Pace.State.resting, .working, .waiting(.stuck)].indices, id: \.self) { state in
                                let pace = Pace(
                                    id: "p", hours: days[row],
                                    state: [Pace.State.resting, .working, .waiting(.stuck)][state])
                                ZStack {
                                    Color(hex: 0x2B62A0)
                                    CourseShape(pace: pace, side: .below).fill(Color(hex: 0x1D3F6B))
                                    CourseLine(pace: pace)
                                }
                                .frame(width: 180, height: 90)
                                .clipShape(.rect(cornerRadius: 20))
                            }
                        }
                    }
                }
                .padding(12)
                .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let picture = try #require(renderer.uiImage?.pngData())
                guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { continue }
                try picture.write(to: URL(filePath: folder).appending(path: "course \(scheme).png"))
            }
        }
    }
#endif
