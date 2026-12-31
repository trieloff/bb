import Foundation

/// What the car shows, in words, apart from how CarPlay shows it.
enum CarPlan {
    enum Problem: Equatable {
        /// Not paired yet, or no longer.
        case needsPhone
        /// The server has no bb-decisions, or one from before the queue.
        case noQueue
        case unreachable

        init(_ error: any Error) {
            self =
                switch error {
                case ServerLink.Failure.needsApp, ServerLink.Failure.status(401),
                    ServerLink.Failure.status(403):
                    .needsPhone
                case ServerLink.Failure.status(404), ServerLink.Failure.status(501), is DecodingError:
                    .noQueue
                default: .unreachable
                }
        }

        /// Apple allows nothing here that sends a driver to the iPhone.
        var words: String {
            switch self {
            case .needsPhone: "Not connected to bb"
            case .noQueue: "Needs bb’s Decisions plugin"
            case .unreachable: "Can’t reach bb"
            }
        }
    }

    /// What the list says while nothing is in it.
    struct Blank: Equatable {
        let title: String
        var detail: String?
        var isBusy = false
        var canTryAgain = false

        /// - Parameter isRead: whether the server has said what waits.
        init(isRead: Bool, problem: Problem?, isTalkOver: Bool) {
            if let problem {
                title = problem.words
                canTryAgain = problem == .unreachable
                return
            }
            // Keys and small things may still wait, so it's not "Nothing for you".
            let state = isRead ? "Nothing to decide" : "Getting what’s for you"
            title = isTalkOver ? "Talk ended" : state
            detail = isTalkOver ? state : nil
            isBusy = !isRead
        }
    }

    /// How the talk looks. CarPlay takes no more than five.
    enum Voice: String, CaseIterable {
        case connecting, listening, working, speaking, muted

        /// The same as elsewhere, with its words and times.
        var orb: OrbState {
            switch self {
            case .connecting: .connecting
            case .listening: .listening
            case .working: .working
            case .speaking: .speaking
            case .muted: .muted
            }
        }

        /// Nil without a talk.
        @MainActor
        init?(_ line: OpenLine) {
            switch line.state {
            case .idle, .over: return nil
            case .connecting, .broken: self = .connecting
            case .open:
                self =
                    line.voice == .doubbleV ? .speaking : line.isWorking ? .working : line.isMuted ? .muted : .listening
            }
        }
    }

    /// One thing that waits, as a row.
    struct Row: Equatable, Identifiable {
        let entry: Attention.Entry
        let title: String
        let detail: String
        var id: Attention.Entry.ID { entry.id }

        init(_ entry: Attention.Entry) {
            self.entry = entry
            title = entry.short ?? entry.text
            detail = entry.name
        }
    }

    /// What can be decided while driving. Keys and passwords can't be typed there, and
    /// the small things to do by hand can wait.
    static func rows(_ stops: [Attention.Stop], most: Int) -> [Row] {
        stops.flatMap(\.entries).filter { $0.kind != .secret && $0.kind != .loose }.prefix(most).map { Row($0) }
    }

    /// The answers that take one tap. The others need the iPhone, or a word.
    static func answers(to entry: Attention.Entry, most: Int) -> [AttentionChoice] {
        let direct = entry.choices.filter { if case .answer = $0.effect { true } else { false } }
        guard direct.count > most else { return direct }
        // The suggested one is never the one that's missing.
        let main = direct.filter(\.isMain)
        let kept = Set((main + direct.filter { !$0.isMain }).prefix(most).map(\.id))
        return direct.filter { kept.contains($0.id) }
    }

    /// Where one of an entry's pictures comes from.
    struct PictureSource {
        let entry: Attention.Entry
        let itemID: String
        let address: String
        let place: ThreadBoard.CardPicture
        let showing: Showing
        let picture: CarDesk.Picture
    }

    static func pictures(of entry: Attention.Entry) -> [PictureSource] {
        guard case .card(let itemID) = entry.source else { return [] }
        let about = questionPictures(of: entry).map { index, image in
            PictureSource(
                entry: entry, itemID: itemID, address: image.image, place: .context(index), showing: image.showing,
                picture: .init(.question(index), on: entry))
        }
        let options = entry.options.enumerated().compactMap { index, option in
            (option.isPictured ? option.image : nil).map {
                PictureSource(
                    entry: entry, itemID: itemID, address: $0, place: .option(index), showing: option.showing,
                    picture: .init(.choice(option.value), on: entry))
            }
        }
        return about + options
    }

    /// What a question is about, as many as fit into a row: the answers are below, and
    /// nobody should have to scroll to them while driving.
    static func questionPictures(
        of entry: Attention.Entry
    ) -> [(index: Int, image: Attention.Entry.ContextImage)] {
        guard entry.questionPictures != nil else { return [] }
        return entry.contextImages.enumerated().filter { $0.element.showing != .recording }.prefix(3).map { ($0.offset, $0.element) }
    }

    /// Whether the answers are to be looked at, as designs and colours are.
    static func isVisual(_ entry: Attention.Entry) -> Bool {
        answers(to: entry, most: .max).contains(where: isVisual)
    }

    static func isVisual(_ choice: AttentionChoice) -> Bool {
        choice.picture != nil || choice.swatch != nil
    }

    /// Without the code of a colour, which is shown instead.
    static func title(of choice: AttentionChoice) -> String {
        guard let code = choice.swatch else { return choice.title }
        let name = choice.title.replacing(code, with: "").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? choice.title : name
    }
}
