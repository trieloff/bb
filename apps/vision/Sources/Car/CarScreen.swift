import CarPlay
import Observation
import SwiftUI

/// The templates on the car's screen: a list of what waits, one card of it with its
/// answers, and the talk over either.
@MainActor
final class CarScreen: NSObject {
    /// Whether a car shows the app, where the talk belongs then.
    private(set) static var isOpen = false

    private let controller: CPInterfaceController
    private let desk: CarDesk
    private let list = CPListTemplate(title: "DoubbleVision", sections: [])
    private var voice: CPVoiceControlTemplate?
    private var card: (entry: Attention.Entry.ID, template: CPListTemplate)?
    private var shown: [CarPlan.Row]?
    private var following: [Task<Void, Never>] = []

    /// Somebody can see it, so it should be right.
    var isSeen = false { didSet { if isSeen != oldValue { desk.follow(isSeen) } } }

    init(_ controller: CPInterfaceController, desk: CarDesk) {
        self.controller = controller
        self.desk = desk
        super.init()
    }

    func open() {
        Self.isOpen = true
        list.showsSpinnerWhileEmpty = desk.hasServer
        controller.delegate = self
        controller.setRootTemplate(list, animated: false, completion: nil)
        following = [
            follow({ [desk] in (desk.stops, desk.problem) }) { [weak self] in self?.showList() },
            follow({ [desk] in CarPlan.Voice(desk.line) }) { [weak self] in self?.showVoice() },
            follow({ [desk] in (desk.line.reason, desk.desk.failure?.reason) }) { [weak self] in self?.showTrouble() },
            follow({ [desk] in (desk.desk.undoable?.text, desk.line.answers) }) { [weak self] in self?.showButtons() },
        ]
        talk()
    }

    func close() {
        Self.isOpen = false
        following.forEach { $0.cancel() }
        following = []
        desk.close()
    }

    func talk() { if !desk.line.isLive { Task { await desk.talk() } } }

    private func follow<Value>(
        _ value: @escaping @MainActor () -> Value, _ show: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> where Value: Sendable {
        Task { for await _ in Observations(value) { show() } }
    }

    // MARK: - What waits

    private func showList() {
        if let stops = desk.stops {
            let rows = CarPlan.rows(stops, most: Int(CPListTemplate.maximumItemCount))
            if rows != shown {
                shown = rows
                list.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows.map(item))])
            }
            if let card, !rows.contains(where: { $0.id == card.entry }) { leave(card.template) }
        }
        let words = desk.stops != nil ? "Nothing needs you" : desk.problem?.words
        list.showsSpinnerWhileEmpty = words == nil
        list.emptyViewTitleVariants = words.map { [$0] } ?? []
    }

    private func item(_ row: CarPlan.Row) -> CPListItem {
        let item = CPListItem(
            text: row.title, detailText: row.detail, image: CarSign.image(row.entry.kind))
        item.accessoryType = .disclosureIndicator
        item.handler = { [weak self] _, done in
            self?.open(row.entry)
            done()
        }
        return item
    }

    /// Its card, and the talk goes on about it.
    private func open(_ entry: Attention.Entry) {
        // Rows, as the talk would lie over buttons at the bottom.
        let question = CPListItem(text: entry.text, detailText: entry.detail)
        let answers = CarPlan.answers(to: entry, most: 4).map { item($0, on: entry) }
        let template = CPListTemplate(
            title: entry.name, sections: [CPListSection(items: [question] + answers)])
        card = (entry.id, template)
        controller.pushTemplate(template, animated: true, completion: nil)
        let subject = OpenLine.Subject(threadID: entry.threadID, entryID: entry.id)
        if desk.line.isLive { desk.line.look(at: subject) } else { Task { await desk.talk(about: entry) } }
    }

    private func item(_ choice: AttentionChoice, on entry: Attention.Entry) -> CPListItem {
        let item = CPListItem(text: choice.title, detailText: choice.subtitle, image: CarSign.image(choice))
        item.handler = { [weak self] _, done in
            done()
            guard let self, case .answer(let answer) = choice.effect else { return }
            Task { await self.desk.give(answer, to: entry, saying: choice.receipt) }
        }
        return item
    }

    /// It was answered, here or by voice.
    private func leave(_ template: CPListTemplate) {
        card = nil
        if controller.topTemplate === template {
            controller.popToRootTemplate(animated: true, completion: nil)
        }
    }

    /// Talk, and Undo while there's something to take back.
    private func showButtons() {
        var buttons: [CPBarButton] = []
        if desk.desk.undoable != nil {
            buttons.append(CPBarButton(title: "Undo") { [desk] _ in Task { await desk.undo() } })
        } else if let answer = desk.line.answers.last {
            buttons.append(CPBarButton(title: "Undo") { [desk] _ in desk.line.undo(answer) })
        }
        if !desk.line.isLive, desk.hasServer {
            buttons.append(CPBarButton(title: "Talk") { [weak self] _ in self?.talk() })
        }
        list.trailingNavigationBarButtons = buttons
    }

    // MARK: - The talk

    private func showVoice() {
        showButtons()
        guard let state = CarPlan.Voice(desk.line) else { return hideVoice() }
        if let voice {
            voice.activateVoiceControlState(withIdentifier: state.rawValue)
            return
        }
        let voice = CPVoiceControlTemplate(voiceControlStates: CarPlan.Voice.allCases.map(look))
        self.voice = voice
        let begin: (Bool, (any Error)?) -> Void = { [weak self] _, _ in
            guard let self, let now = CarPlan.Voice(desk.line) else { return }
            self.voice?.activateVoiceControlState(withIdentifier: now.rawValue)
        }
        if #available(iOS 27, *) {
            controller.showOverlayTemplate(voice, animated: true, completion: begin)
        } else {
            controller.presentTemplate(voice, animated: true, completion: begin)
        }
    }

    private func hideVoice() {
        guard voice != nil else { return }
        voice = nil
        if #available(iOS 27, *) {
            controller.hideOverlayTemplate(animated: true, completion: nil)
        } else {
            controller.dismissTemplate(animated: true, completion: nil)
        }
    }

    private func look(_ state: CarPlan.Voice) -> CPVoiceControlState {
        let look = CPVoiceControlState(
            identifier: state.rawValue, titleVariants: [state.words], image: CarSign.voice(state),
            repeats: true)
        guard #available(iOS 26.4, *) else { return look }
        let end = CPButton(image: CarSign.button("phone.down.fill")) { [desk] _ in
            desk.line.hangUp()
        }
        end.title = "End"
        let isMuted = state == .muted
        let mute = CPButton(image: CarSign.button(isMuted ? "microphone.fill" : "microphone.slash.fill")) {
            [desk] _ in desk.line.setMuted(!isMuted)
        }
        mute.title = isMuted ? "Unmute" : "Mute"
        look.actionButtons = state == .connecting ? [end] : [mute, end]
        return look
    }

    /// Why the talk is over, or why an answer didn't go out.
    private func showTrouble() {
        guard let words = desk.desk.failure?.reason ?? desk.line.reason else { return }
        desk.desk.failure = nil
        desk.line.forget()
        let alert = CPAlertTemplate(
            titleVariants: [words],
            actions: [
                CPAlertAction(title: "OK", style: .cancel) { [controller] _ in
                    controller.dismissTemplate(animated: true, completion: nil)
                }
            ])
        controller.presentTemplate(alert, animated: true, completion: { _, _ in })
    }
}

extension CarScreen: CPInterfaceControllerDelegate {
    /// Closed by hand, the talk is over. Behind the map it goes on.
    nonisolated func templateDidDisappear(_ template: CPTemplate, animated: Bool) {
        MainActor.assumeIsolated {
            guard template === voice, isSeen else { return }
            voice = nil
            desk.line.hangUp()
        }
    }
}
