#if os(iOS)
    import SwiftUI
    import Testing

    @testable import BBVision

    @MainActor
    struct PaletteTests {
        private func row(_ id: String) -> Palette.Row {
            Palette.Row(
                aim: .thread(ThreadReference(profileID: "s", threadID: id, projectID: nil)),
                sign: .symbol("circle"), title: MarkedText(id, ranges: []))
        }

        private func palette(
            _ recents: [String] = ["a", "b", "c"], first: Int = 1,
            find: @escaping Palette.Find = { _, _ in [] }
        ) -> Palette {
            Palette(recents: recents.map(row), first: first, find: find)
        }

        @Test func beginsWithTheThreadBefore() {
            #expect(palette().chosen == row("b"))
            #expect(palette(["a"]).chosen == row("a"))
            #expect(palette([]).chosen == nil)
        }

        @Test func goesAroundTheEnd() {
            let palette = palette()
            palette.move(by: -1)
            palette.move(by: -1)
            #expect(palette.chosen == row("c"))
            palette.move(by: 1)
            #expect(palette.chosen == row("a"))
        }

        @Test func endsWithTheSearch() async {
            let palette = palette { words, _ in [self.row(words)] }
            palette.type(" kettle ")
            #expect(await palette.settled() == row("kettle"))
            #expect(palette.rows.dropFirst().map(\.aim) == [.search("kettle"), .ask("kettle")])
            palette.type("k")
            _ = await palette.settled()
            #expect(palette.rows.last?.aim == .search("k"))
            palette.type("")
            #expect(palette.chosen == row("b"))
        }

        /// Return may come before what the last letter finds.
        @Test func waitsForTheLastLetter() async {
            let palette = palette { words, _ in
                try? await Task.sleep(for: .milliseconds(words.count == 1 ? 80 : 20))
                return [self.row(words)]
            }
            palette.type("k")
            async let chosen = palette.settled()
            palette.type("ke")
            #expect(await chosen == row("ke"))
        }

        @Test func keepsTheChoiceWhenMoreIsFound() async {
            var found = ["x", "y"]
            let palette = palette { _, _ in found.map(self.row) }
            palette.type("w")
            _ = await palette.settled()
            palette.move(by: 1)
            found = ["w", "x", "y"]
            palette.lookAgain()
            #expect(await palette.settled() == row("y"))
        }

        @Test func choosesWithThePointerOnlyOnceItMoves() {
            let palette = palette()
            palette.point(at: row("c").id, CGPoint(x: 5, y: 5))
            #expect(palette.chosen == row("b"))
            palette.point(at: row("c").id, CGPoint(x: 5, y: 9))
            #expect(palette.chosen == row("c"))
        }

        @Test func hasNoMoreRowsThanFit() async {
            let palette = palette(["a", "b", "c", "d", "e"]) { _, most in
                (0..<9).prefix(most).map { self.row("\($0)") }
            }
            palette.makeRoom(for: 4)
            #expect(palette.rows.count == 4)
            palette.type("wa")
            _ = await palette.settled()
            #expect(palette.rows.map(\.id).suffix(2) == ["search", "ask"] && palette.rows.count == 4)
        }

        // MARK: - What it finds

        @Test func asksTheSameCodeAsAMention() async throws {
            let engine = try TimelineEngine()
            let threads = [("t1", "Fix the kettle"), ("t2", "Paint the kettle"), ("t3", "Water the plants")]
                .map { id, title in
                    ThreadSummary(
                        id: id, projectID: "p1", projectName: "Kitchen", title: title, state: .idle,
                        isUnread: false, isPinned: false, updatedAt: .now)
                }
            let project = ProjectSummary(id: "p1", name: "Kitchen", threads: threads)
            try await engine.learnPlaces(of: "s", PalettePlaces([project]))
            func find(_ words: String) async throws -> [PaletteHit] {
                try await engine.palette(
                    PromptQuestion([
                        "server": .of("s"), "query": .of(words), "threadId": .of("t1"),
                        "recents": .of(["t1", "t2"]),
                        "commands": .of([PaletteCommand.Name(id: "pin", title: "Pin", words: ["Keep"])]),
                        "most": .of(7),
                    ]))
            }
            #expect(try await find("ketle").map(\.id) == ["t2", "t1"])
            #expect(try await find("kitchen").first?.kind == .project)
            #expect(try await find("keep").first?.id == "pin")
            let hit = try #require(try await find("plants water").first)
            #expect(hit.marked.marks.map { hit.title[$0] } == ["Water", "plants"])
        }

        /// Of two, the one that looks after nothing else.
        @Test func findsAProjectForItsCoordinator() async throws {
            let threads = [("t1", "Kitchen Coordinator"), ("t2", "House")].map { id, title in
                ThreadSummary(
                    id: id, projectID: "p1", projectName: "Kitchen", title: title, state: .idle,
                    isUnread: false, isPinned: false, updatedAt: .now)
            }
            let projects = [
                ProjectSummary(id: "p1", name: "Kitchen", threads: threads),
                ProjectSummary(id: "p2", name: "Attic", threads: []),
                ProjectSummary(id: "p3", name: "Kitchen of old", threads: []),
            ]
            func coordinator(_ id: String, _ projects: [String]) -> Coordinator {
                Coordinator(id: id, projectIDs: projects, headline: nil, openQuestions: 0, openThreads: 0)
            }
            var decisions = Decisions()
            decisions.coordinators = [
                "t1": coordinator("t1", ["p1"]), "t2": coordinator("t2", ["p1", "p2"]),
            ]
            decisions.projects = ["p3": ProjectState(isArchived: true)]
            #expect(decisions.coordinators(of: projects).mapValues(\.id) == ["p1": "t1", "p2": "t2"])

            let engine = try TimelineEngine()
            try await engine.learnPlaces(of: "s", PalettePlaces(projects, decisions))
            #expect(try await engine.projects("kithcen", of: "s").map(\.id) == ["p1", "p3"])
            let hits = try await engine.palette(
                PromptQuestion([
                    "server": .of("s"), "query": .of("kitchen"), "threadId": .of(String?.none),
                    "recents": .of([String]()), "commands": .of([PaletteCommand.Name]()), "most": .of(7),
                ]))
            #expect(hits.map(\.id) == ["p1", "p3"] && hits.last?.isArchived == true)
        }

        // MARK: - Who had the keyboard

        /// Asking twice at every depth, it took seconds to open.
        @Test func asksEachViewOnceWhoHasTheKeyboard() {
            final class Asked: UIView {
                var times = 0
                var isWriting = false
                override var isFirstResponder: Bool {
                    times += 1
                    return isWriting
                }
            }
            let views = (0..<14).map { _ in Asked() }
            for (view, next) in zip(views, views.dropFirst()) { view.addSubview(next) }
            views.last?.isWriting = true
            let window = UIWindow()
            window.addSubview(views[0])
            for view in views { view.times = 0 }
            #expect(Writer.interrupt(in: window) != nil)
            #expect(views.dropLast().allSatisfy { $0.times == 1 })
        }

        // MARK: - What it does

        @Test func hasWhatAMenuHas() {
            var done: [String] = []
            func deed(_ title: String, isOn: Bool? = nil, isDisabled: Bool = false) -> Deed {
                Deed(title: title, symbol: "circle", isDisabled: isDisabled, isOn: isOn) {
                    done.append(title)
                }
            }
            let commands = PaletteCommands.commands(of: [
                .signs([deed("Unread"), deed("Snooze", isDisabled: true)]),
                .section([
                    .deed(deed("Pin")), .share(.link(URL(string: "https://example.com")!)),
                    .deed(deed("Coordinator", isOn: true)),
                    .menu(
                        title: "Notifications", symbol: "bell",
                        [.deed(deed("All", isOn: true)), .deed(deed("None", isOn: false))]),
                ]),
            ])
            #expect(
                commands.map(\.title)
                    == ["Mark as unread", "Pin", "No longer a coordinator", "Notifications: None"])
            commands.first?.perform()
            #expect(done == ["Unread"])
        }
    }
#endif
