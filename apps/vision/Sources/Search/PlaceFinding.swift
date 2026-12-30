import Foundation

/// One line of what bb's own code found.
struct PaletteHit: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case thread, project, command }
    let kind: Kind
    let id, title: String
    let marks: [[Int]]
    let projectId, place: String?
    let isArchived: Bool

    var marked: MarkedText {
        MarkedText(title, ranges: marks.compactMap { $0.count == 2 && $0[0] <= $0[1] ? $0[0]..<$0[1] : nil })
    }
}

/// The threads and projects there are, as bb's own code learns them.
struct PalettePlaces: Encodable, Sendable {
    struct Thread: Encodable, Sendable {
        let id, title, projectId: String
        let updatedAt: Double
    }

    struct Project: Encodable, Sendable {
        let id, name: String
        let usedAt: Double
        let isPersonal, isArchived: Bool
        /// The thread its row leads to.
        let coordinatorId: String?
    }

    let threads: [Thread]
    let projects: [Project]

    init(_ projects: [ProjectSummary], _ decisions: Decisions? = nil) {
        let coordinators = decisions?.coordinators(of: projects) ?? [:]
        threads = projects.flatMap(\.threads).map {
            Thread(
                id: $0.id, title: $0.title, projectId: $0.projectID,
                updatedAt: $0.updatedAt.timeIntervalSince1970 * 1000)
        }
        self.projects = projects.map {
            Project(
                id: $0.id, name: $0.name, usedAt: $0.usedAt.timeIntervalSince1970 * 1000,
                isPersonal: $0.isPersonal,
                isArchived: decisions?.projects[$0.id]?.isArchived == true, coordinatorId: coordinators[$0.id]?.id)
        }
    }
}

extension TimelineEngine {
    func learnPlaces(of server: String, _ places: PalettePlaces) throws {
        let json = String(decoding: try JSONEncoder().encode(places), as: UTF8.self)
        _ = try call("learnPlaces", server, json, on: code)
    }

    func palette(_ question: PromptQuestion) throws -> [PaletteHit] {
        try answer("searchPalette", question)
    }

    /// The projects among what the palette would find.
    func projects(_ words: String, of server: String) throws -> [PaletteHit] {
        try answer("searchProjects", PromptQuestion(["server": .of(server), "query": .of(words)]))
    }
}

extension WebShell {
    /// For Search, by the same code as in the palette.
    func findProjects(_ words: String) async -> [PaletteHit] {
        let board = model.board
        guard let engine = try? await TimelineEngine.forPrompts() else { return [] }
        try? await engine.learnPlaces(of: profile.id, PalettePlaces(board.projects, board.decisions))
        return (try? await engine.projects(words, of: profile.id)) ?? []
    }
}
