#if os(visionOS)
    import Foundation
    import RealityKit
    import Testing

    @testable import BBVision

    @MainActor
    struct StationTests {
        private func thread(
            _ id: String, _ state: ThreadSummary.State = .idle, title: String = "T"
        ) -> ThreadSummary {
            ThreadSummary(
                id: id, projectID: "p", projectName: "P", title: title, state: state,
                isUnread: false, isPinned: false, updatedAt: .distantPast)
        }

        @Test func countsWhatACoordinatorReports() {
            let coordinator = Coordinator(
                id: "c", headline: nil, openQuestions: 1, openThreads: 2,
                metrics: .init(open: 2, draft: 3, failing: 3, issues: 63, closedPerDay: 20.6))
            let station = Station(
                thread("c", title: "Webshop Coordinator"), coordinator,
                workers: [thread("a"), thread("b", .running)])
            #expect(station.title == "Webshop")
            #expect(station.workers.map(\.id) == ["b", "a"])
            #expect(station.pulls.map(\.isDraft) == [false, false, true, true, true])
            #expect(station.pulls.map(\.isFailing) == [true, true, true, false, false])
            #expect(
                station.summary
                    == "1 open question, 5 pull requests, 3 failing, 63 open issues, "
                    + "\(20.6.formatted()) done a day, 1 thread running")
        }

        /// A project without a repository has its threads to go by.
        @Test func countsThreadsWithoutARepository() {
            let coordinator = Coordinator(
                id: "c", headline: nil, openQuestions: 0, openThreads: 0,
                archivedPulls: .init(open: 2, draft: 1, merged: 31, closed: 2), threadsPerDay: 4.7)
            let station = Station(thread("c"), coordinator, workers: [])
            #expect(station.pulls.count == 3 && station.throughput == 4.7 && station.isActive)
        }

        @Test func namesOnlyWhatIsLeftToName() {
            #expect(Station.title("slicc-agent coordinator") == "slicc-agent")
            #expect(Station.title("Coordinator") == "Coordinator")
            #expect(Station.title("Release Agent") == "Release Agent")
        }

        /// Who asks stands in front, who works in the middle, and all others on the shelf.
        @Test func standsNearerTheMoreItWants() {
            func station(_ questions: Int, _ own: ThreadSummary.State, _ worker: ThreadSummary.State)
                -> Station
            {
                Station(
                    thread("c", own),
                    Coordinator(id: "c", headline: nil, openQuestions: questions, openThreads: 1),
                    workers: [thread("a", worker)])
            }
            #expect(station(1, .idle, .idle).distance(isAwaited: nil) == .near)
            #expect(station(0, .failed, .idle).distance(isAwaited: nil) == .near)
            #expect(station(0, .unread, .running).distance(isAwaited: nil) == .middle)
            // One just answered goes back at once.
            #expect(station(1, .idle, .running).distance(isAwaited: false) == .middle)
            // Its coordinator looks after that.
            #expect(station(0, .unread, .failed).distance(isAwaited: nil) == .far)
        }

        /// Also one of another project, and one that others were used after.
        @Test func hasWhoAsksInItsCompany() {
            let station = Station(
                thread("c"), Coordinator(id: "c", headline: nil, openQuestions: 0, openThreads: 8),
                workers: (0..<8).map { thread("\($0)", .running) })
            let asking = [thread("c"), thread("7", .running), thread("elsewhere")]
            let company = Set(station.bringingForward(asking).company.map(\.id))
            #expect(company.count == 5 && company.isSuperset(of: ["7", "elsewhere"]))
            #expect(!company.contains("c"))
        }

        @Test(arguments: [1, 5, 43, 90])
        func fitsAllInTheVolume(count: Int) {
            for distance in [Shelf.Distance.near, .middle, .far] {
                let stations = (0..<count).map { (id: "\($0)", distance: distance) }
                let poses = Shelf.poses(of: stations)
                #expect(poses.count == count)
                for pose in poses.values { expectInside(pose, Shelf.slab) }
            }
        }

        @Test func keepsWhoAsksInOrder() {
            let stations = (0..<6).map { (id: "\($0)", distance: Shelf.Distance.near) }
            let poses = Shelf.poses(of: stations + [(id: "w", distance: .middle)])
            let row = ["4", "5", "w"].compactMap { poses[.station($0)]?.place.x }
            #expect(row.count == 3 && row == row.sorted())
            #expect(poses[.station("3")]!.place.z > poses[.station("4")]!.place.z)
        }

        @Test func laysOutWhatAnOpenOneHolds() {
            let columns: [Shelf.Column] = [
                .init(designs: ["d1", "d2", "d3"]),
                .init(worker: "a", works: ["w1", "w2", "w3", "w4"]),
                .init(worker: "b"), .init(worker: "c", works: ["w5"]), .init(worker: "e"),
                .init(worker: "f", designs: ["d4", "d5"], works: ["w6"]),
            ]
            let ids = (0..<43).map(String.init)
            let poses = Shelf.poses(of: ids, open: "7", columns: columns, resting: ["b"])
            #expect(poses.count == 43 + 5 + 11)
            for (piece, pose) in poses {
                if case .work = piece { expectInside(pose, Shelf.sheet) } else { expectInside(pose, Shelf.slab) }
            }
            #expect(poses[.station("7")]?.isSpine == false && poses[.station("8")]?.isSpine == true)
            // What a thread made lies in front of it, the latest on top.
            #expect(poses[.work("w1")]!.place.z > poses[.worker("a")]!.place.z)
            #expect(poses[.work("w1")]!.place.y > poses[.work("w2")]!.place.y)
            #expect(poses[.worker("b")]!.turn != 0 && poses[.worker("a")]!.turn == 0)

            let held = Shelf.poses(of: ids, open: "7", columns: columns, held: "w5")
            #expect(held[.work("w5")]?.scale == Shelf.handScale)
            expectInside(held[.work("w5")]!, Shelf.sheet)
            // Besides it, only b differs, which doesn't rest here.
            #expect(held.count { poses[$0.key] != $0.value } == 2)
        }

        private func expectInside(
            _ pose: Shelf.Pose, _ size: SIMD3<Float>, _ here: SourceLocation = #_sourceLocation
        ) {
            let volume = OverviewVolume.size
            let half = SIMD3<Float>(Float(volume.width), Float(volume.height), Float(volume.depth)) / 2
            let matrix = pose.transform.matrix
            for x in [-size.x / 2, size.x / 2] {
                for y in [0, size.y] {
                    for z in [-size.z / 2, size.z / 2] {
                        let corner = matrix * SIMD4<Float>(x, y, z, 1)
                        let isInside = abs(corner.x) <= half.x && abs(corner.y) <= half.y
                            && abs(corner.z) <= half.z
                        #expect(isInside, "\(corner)", sourceLocation: here)
                    }
                }
            }
        }
    }
#endif
