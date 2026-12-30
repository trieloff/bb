import Observation
import SwiftUI

/// How a thread on show looks, and whether its header is open. What it looks like is
/// settled when it's opened: news of it only shows the next time, or if the person
/// chose it.
@MainActor
@Observable
final class SkyLook {
    var isOpen = false
    /// How often the person chose.
    private var choices = 0
    @ObservationIgnored private var held: Cover?
    @ObservationIgnored private var shown: ThreadReference?
    /// Whether the thread was on show already. A colour that only comes then fades in.
    @ObservationIgnored private(set) var fades = false

    func cover(of thread: ThreadReference, on board: ThreadBoard) -> Cover? {
        _ = choices
        fades = shown == thread
        shown = thread
        if let held, held.threadId == thread.threadID { return held }
        held = board.cover(of: thread)
        return held
    }

    func take(_ cover: Cover?) {
        guard let cover, cover.threadId == held?.threadId else { return }
        held = cover
        choices += 1
    }
}

extension ThreadBoard {
    /// Nil for a thread that isn't known here.
    func cover(of reference: ThreadReference) -> Cover? {
        guard reference.profileID == session?.profile.id else { return nil }
        return covers.covers[reference.threadID] ?? thread(reference.threadID).map(cover)
    }

    /// Also of a thread that isn't known here, which has the colour of its name for the time being.
    func cover(of threadID: String, named name: String) -> Cover {
        if let cover = covers.covers[threadID] { return cover }
        if let thread = thread(threadID) { return cover(of: thread) }
        covers.want(threadID)
        return Cover(threadID: threadID, name: name, isAlone: false)
    }

    /// Without the plugin, looks for the last picture in a thread.
    func findPicture(of thread: ThreadSummary) async {
        guard covers.isMissing, let session else { return }
        await finder.find(in: thread, cover(of: thread), for: covers, session)
    }

    func cover(of thread: ThreadSummary) -> Cover {
        if let cover = covers.covers[thread.id] { return cover }
        covers.want(thread.id)
        let isPersonal = thread.projectID == ThreadReference.personalProjectID
            || projects.contains { $0.id == thread.projectID && $0.isPersonal }
        let isNamed = !isPersonal && !thread.projectName.isEmpty
        return Cover(
            threadID: thread.id, name: isNamed ? thread.projectName : thread.title,
            isAlone: !isNamed || decisions?.coordinators[thread.id] != nil)
    }

    /// The same for a thread wherever it's shown.
    func drawing(of threadID: String) -> ThreadDrawing {
        let cover = covers.covers[threadID]
        return ThreadDrawing(
            threadID: threadID,
            createdAt: cover?.createdAt.map(Date.init(milliseconds:)) ?? thread(threadID)?.createdAt,
            languages: cover?.languages)
    }

    /// What stands for a thread among others has these; nil for one that isn't known here.
    func colours(of threadID: String) -> SkyColours? {
        if let cover = covers.covers[threadID] { return SkyColours(hue: cover.hue) }
        return thread(threadID).map(colours)
    }

    func colours(of thread: ThreadSummary) -> SkyColours { SkyColours(hue: cover(of: thread).hue) }

    /// A thread with those that belong to it, as the lists have them.
    func family(of threadID: String) -> ThreadFamily? {
        guard let thread = thread(threadID) else { return nil }
        let known = decisions ?? Decisions()
        let threads = threads.contains { $0.id == threadID } ? threads : threads + [thread]
        let families = ThreadFamily.families(
            of: threads, coordinators: Set(known.coordinators.keys),
            on: {
                known.coordinators[$0.id] != nil
                    ? .coordinators : ThreadShelves.shelf(of: $0, known, at: time)
            },
            since: \.attentionAt)
        return families.lazy.compactMap { $0.family(of: threadID) }.first
    }
}
