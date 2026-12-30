import CarPlay
import Observation
import SwiftUI

/// The templates on the car's screen. The talk fills it, as it does the watch. Behind it is
/// what waits, with large pictures to choose from, and there the talk goes on in a corner.
@MainActor
final class CarScreen: NSObject {
    /// Whether a car shows the app, where the talk belongs then.
    private(set) static var isOpen = false

    private let controller: CPInterfaceController
    private let desk: CarDesk
    private let list = CPListTemplate(title: "DoubbleVision", sections: [])
    private var voice: (template: CPVoiceControlTemplate, isLarge: Bool)?
    /// What CarPlay was last told to show of the talk, and when.
    private var look: (state: CarPlan.Voice, since: ContinuousClock.Instant)?
    private var turning: Task<Void, Never>?
    /// CarPlay ignores a state that comes too soon after another, and says nothing of it.
    private static let calm = Duration.seconds(0.5)
    /// Whether the talk has the whole screen, rather than a corner of it.
    private var isLarge = true
    /// While one template makes room for another, CarPlay takes no third.
    private var isMoving = false
    private var alert: CPAlertTemplate?
    private var card: (entry: Attention.Entry, template: CPListTemplate)?
    private var shown: Shown?
    private var following: [Task<Void, Never>] = []

    private struct Shown: Equatable {
        let rows: [CarPlan.Row]
        let pictures: [CarDesk.Picture: UIImage]
        /// Nil with rows, which stay as they are through a tunnel.
        let blank: CarPlan.Blank?
    }

    /// Somebody can see it, so it should be right.
    var isSeen = false { didSet { if isSeen != oldValue { desk.follow(isSeen) } } }

    init(_ controller: CPInterfaceController, desk: CarDesk) {
        self.controller = controller
        self.desk = desk
        super.init()
    }

    func open() {
        Self.isOpen = true
        showList()
        controller.delegate = self
        controller.setRootTemplate(list, animated: false, completion: nil)
        following = [
            follow({ [desk] in (desk.stops, desk.problem, desk.pictures, desk.line.state == .over) }) { [weak self] in
                self?.showList()
            },
            follow({ [desk] in CarPlan.Voice(desk.line) }) { [weak self] in self?.showTalk() },
            follow({ [desk] in (desk.line.subject, desk.line.isLive) }) { [weak self] in self?.prepareOrb() },
            follow({ [desk] in (desk.line.reason, desk.desk.failure?.reason) }) { [weak self] in self?.showTalk() },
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

    /// Leaves a talk that goes on as it is.
    func talk() {
        guard !desk.line.isLive else { return }
        isLarge = true
        Task { await desk.talk() }
    }

    /// The whole screen for it, whether or not it has begun.
    private func talk(about entry: Attention.Entry?) {
        isLarge = true
        if desk.line.isLive {
            showTalk()
        } else {
            Task { await desk.talk(about: entry) }
        }
    }

    private func follow<Value>(
        _ value: @escaping @MainActor () -> Value, _ show: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> where Value: Sendable {
        Task { for await _ in Observations(value) { show() } }
    }

    // MARK: - What waits

    private func showList() {
        let rows = CarPlan.rows(desk.stops ?? [], most: Int(CPListTemplate.maximumItemCount))
        let blank =
            rows.isEmpty
            ? CarPlan.Blank(isRead: desk.stops != nil, problem: desk.problem, isTalkOver: desk.line.state == .over)
            : nil
        let now = Shown(rows: rows, pictures: desk.pictures, blank: blank)
        if now != shown {
            shown = now
            // CarPlay draws these only along with the sections.
            list.showsSpinnerWhileEmpty = blank?.isBusy ?? false
            list.emptyViewTitleVariants = [blank?.title].compactMap(\.self)
            list.emptyViewSubtitleVariants = [blank?.detail].compactMap(\.self)
            list.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows.map(item))])
            if let card { card.template.updateSections(sections(of: card.entry)) }
        }
        prepareOrb()
        if desk.stops != nil, let card, !rows.contains(where: { $0.id == card.entry.id }) { leave(card.template) }
        showButtons()
    }

    /// Designs and colours to choose from are there at once, the rest a tap away.
    private func item(_ row: CarPlan.Row) -> any CPListTemplateItem {
        let open: (any CPSelectableListItem, @escaping () -> Void) -> Void = { [weak self] _, done in
            self?.open(row.entry)
            done()
        }
        if CarPlan.isVisual(row.entry) {
            let item = pictures(row.title, of: row.entry, inOneRow: true)
            item.handler = open
            return item
        }
        let item = CPListItem(
            text: row.title, detailText: row.detail, image: CarSign.tile(row.entry.shown, row.entry.kind))
        item.accessoryType = .disclosureIndicator
        item.handler = open
        return item
    }

    /// Its card, and the talk goes on about it.
    private func open(_ entry: Attention.Entry) {
        let template = CPListTemplate(
            title: isFull(entry) ? CarPlan.Row(entry).title : entry.name, sections: sections(of: entry))
        card = (entry, template)
        prepareOrb()
        showButtons()
        controller.pushTemplate(template, animated: true, completion: nil)
        desk.line.look(at: OpenLine.Subject(threadID: entry.threadID, entryID: entry.id))
    }

    /// Rows and pictures, as the talk would lie over buttons at the bottom.
    private func sections(of entry: Attention.Entry) -> [CPListSection] {
        let others = CarPlan.answers(to: entry, most: 4).filter { !CarPlan.isVisual($0) }
        var items: [any CPListTemplateItem] = others.map { item($0, on: entry) }
        if CarPlan.isVisual(entry) { items.insert(pictures(nil, of: entry, inOneRow: false), at: 0) }
        if let row = questionPictures(of: entry) { items.insert(row, at: 0) }
        return [CPListSection(items: items, header: isFull(entry) ? nil : entry.text, sectionIndexTitle: nil)]
    }

    private func pictures(
        _ title: String?, of entry: Attention.Entry, inOneRow: Bool
    ) -> CPListImageRowItem {
        let choices = CarPlan.answers(to: entry, most: CPMaximumNumberOfGridImages).filter(CarPlan.isVisual)
        let cards = choices.map { choice in
            let picture = desk.pictures[CarDesk.Picture(.choice(choice.id), on: entry)]
            return card(
                picture, choice.swatch, CarPlan.title(of: choice), choice.isMain ? "Suggested" : nil)
        }
        let item = CPListImageRowItem(text: title, cardElements: cards, allowsMultipleLines: !inOneRow)
        item.listImageRowHandler = { [weak self] _, index, done in
            done()
            if choices.indices.contains(index) { self?.give(choices[index], to: entry) }
        }
        return item
    }

    /// Two rows of pictures leave no room for the question but in the page's title. Else
    /// the talk's corner would cover the names of the answers.
    private func isFull(_ entry: Attention.Entry) -> Bool {
        CarPlan.isVisual(entry) && !CarPlan.questionPictures(of: entry).isEmpty
    }

    /// What it's about, over the answers, and only to look at.
    private func questionPictures(of entry: Attention.Entry) -> CPListImageRowItem? {
        let cards = CarPlan.questionPictures(of: entry).map { index, _ in
            card(desk.pictures[CarDesk.Picture(.question(index), on: entry)], nil, nil, nil)
        }
        guard !cards.isEmpty else { return nil }
        let item = CPListImageRowItem(text: nil, cardElements: cards, allowsMultipleLines: false)
        item.listImageRowHandler = { _, _, done in done() }
        return item
    }

    /// As wide as three fit beside each other, which is the largest CarPlay has.
    private func card(
        _ picture: UIImage?, _ swatch: String?, _ title: String?, _ subtitle: String?
    ) -> CPListImageRowItemCardElement {
        let isNamed = title != nil
        guard #available(iOS 26.4, *) else {
            return CPListImageRowItemCardElement(
                image: CarSign.card(
                    picture, swatch, CPListImageRowItemCardElement.maximumFullHeightImageSize,
                    isNamed: isNamed),
                showsImageFullHeight: true, title: title, subtitle: subtitle, tintColor: nil)
        }
        var size = CGSize(width: 360, height: 225)
        if #available(iOS 27, *) { size = CPThumbnailImage.maximumImageSize(forAspectRatio: 1.6) }
        return CPListImageRowItemCardElement(
            thumbnail: CPThumbnailImage(image: CarSign.card(picture, swatch, size, isNamed: isNamed)),
            title: title, subtitle: subtitle, tintColor: nil)
    }

    private func item(_ choice: AttentionChoice, on entry: Attention.Entry) -> CPListItem {
        let item = CPListItem(
            text: CarPlan.title(of: choice), detailText: choice.isMain ? "Suggested" : nil)
        item.handler = { [weak self] _, done in
            done()
            self?.give(choice, to: entry)
        }
        return item
    }

    private func give(_ choice: AttentionChoice, to entry: Attention.Entry) {
        guard case .answer(let answer) = choice.effect else { return }
        Task { await desk.give(answer, to: entry, saying: choice.receipt) }
    }

    /// It was answered, here or by voice.
    private func leave(_ template: CPListTemplate) {
        card = nil
        prepareOrb()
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
        if desk.hasServer {
            let subject = card?.entry
            card?.template.trailingNavigationBarButtons = [
                CPBarButton(title: "Talk") { [weak self] _ in self?.talk(about: subject) }
            ]
            buttons.append(CPBarButton(title: "Talk") { [weak self] _ in self?.talk(about: nil) })
        }
        list.trailingNavigationBarButtons = buttons
        list.leadingNavigationBarButtons =
            shown?.blank?.canTryAgain == true
            ? [CPBarButton(title: "Try again") { [desk] _ in desk.tryAgain() }]
            : []
        showVoiceButtons()
    }

    // MARK: - The talk

    /// Whose "Talk" is in reach, or whom the talk is about already.
    private func prepareOrb() {
        desk.mirror(card?.entry.threadID ?? (desk.line.isLive ? desk.line.subject?.threadID : nil))
    }

    /// Has the talk where it belongs, or why it's over. One step at a time, and the next
    /// once CarPlay is done with it.
    private func showTalk() {
        showButtons()
        guard !isMoving else { return }
        let state = CarPlan.Voice(desk.line)
        guard voice?.isLarge == state.map({ _ in isLarge }) else {
            if voice != nil { hideVoice() } else if alert == nil { showVoice() }
            return
        }
        if let state { turn(to: state) }
        if alert == nil, voice?.isLarge != true { showTrouble() }
    }

    /// Shows the latest state, once CarPlay takes another.
    private func turn(to state: CarPlan.Voice) {
        turning?.cancel()
        guard let voice, state != look?.state else { return }
        let rest = look.map { Self.calm - ($0.since.duration(to: .now)) } ?? .zero
        guard rest <= .zero else {
            turning = Task { [weak self] in
                try? await Task.sleep(for: rest)
                if !Task.isCancelled { self?.turn(to: state) }
            }
            return
        }
        look = (state, .now)
        voice.template.activateVoiceControlState(withIdentifier: state.rawValue)
    }

    private func showVoice() {
        isMoving = true
        Task {
            let plain = await desk.orb.plain.value
            isMoving = false
            guard Self.isOpen else { return }
            // It may be over by now.
            if CarPlan.Voice(desk.line) == nil { showTalk() } else { showVoice(plain) }
        }
    }

    private func showVoice(_ plain: CarOrb.Frames) {
        // CarPlay takes no other pictures once it has these.
        let painted = desk.orb.frames(about: desk.line.subject?.threadID)
        let states = CarPlan.Voice.allCases.map { picture(of: $0, painted?[$0] ?? plain[$0] ?? []) }
        let template = CPVoiceControlTemplate(voiceControlStates: states)
        voice = (template, isLarge)
        look = nil
        isMoving = true
        showVoiceButtons()
        let done: (Bool, (any Error)?) -> Void = { [weak self] isThere, _ in
            guard let self else { return }
            isMoving = false
            guard isThere else { return voice = nil }
            showTalk()
        }
        if #available(iOS 27, *), !isLarge {
            controller.showOverlayTemplate(template, animated: true, completion: done)
        } else {
            controller.presentTemplate(template, animated: true, completion: done)
        }
    }

    private func hideVoice() {
        guard let old = voice else { return }
        voice = nil
        isMoving = true
        let done: (Bool, (any Error)?) -> Void = { [weak self] _, _ in
            self?.isMoving = false
            self?.showTalk()
        }
        if #available(iOS 27, *), !old.isLarge {
            controller.hideOverlayTemplate(animated: true, completion: done)
        } else {
            controller.dismissTemplate(animated: true, completion: done)
        }
    }

    /// Around the large talk: its end, its microphone, and the way to what waits.
    private func showVoiceButtons() {
        guard #available(iOS 26.4, *), let voice, voice.isLarge else { return }
        voice.template.leadingNavigationBarButtons = [
            CPBarButton(image: CarSign.bar("phone.down.fill")) { [desk] _ in desk.line.hangUp() }
        ]
        var buttons: [CPBarButton] = []
        let state = CarPlan.Voice(desk.line)
        if let state, state != .connecting {
            let isMuted = desk.line.isMuted
            let sign = CarSign.bar(isMuted ? "mic.slash.fill" : "mic.fill")
            buttons.append(CPBarButton(image: sign) { [desk] _ in desk.line.setMuted(!isMuted) })
        }
        if let count = shown?.rows.count, count > 0 {
            buttons.append(CPBarButton(title: Word.waiting(count)) { [weak self] _ in self?.goToList() })
        }
        voice.template.trailingNavigationBarButtons = buttons
    }

    /// Before iOS 27 the talk has no corner to go to, and Apple wants it seen while it goes on.
    private func goToList() {
        isLarge = false
        if #available(iOS 27, *) { showTalk() } else { desk.line.hangUp() }
    }

    private func picture(of state: CarPlan.Voice, _ frames: [UIImage]) -> CPVoiceControlState {
        let orb = CarSign.voice(state, frames)
        guard isLarge, #available(iOS 27, *) else {
            // In its corner it has CarPlay's own button to end it.
            return CPVoiceControlState(
                identifier: state.rawValue, titleVariants: [state.orb.title], image: orb,
                repeats: true)
        }
        return CPVoiceControlState(
            identifier: state.rawValue, titleVariants: [state.orb.title], image: orb,
            backgroundImage: CarSign.backdrop, repeats: true)
    }

    /// Why the talk is over, or why an answer didn't go out.
    private func showTrouble() {
        guard let words = desk.desk.failure?.reason ?? desk.line.reason else { return }
        desk.desk.failure = nil
        desk.line.forget()
        let alert = CPAlertTemplate(
            titleVariants: [words],
            actions: [
                CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
                    self?.controller.dismissTemplate(animated: true) { _, _ in
                        self?.alert = nil
                        self?.showTalk()
                    }
                }
            ])
        self.alert = alert
        controller.presentTemplate(alert, animated: true) { [weak self] isThere, _ in
            if !isThere { self?.alert = nil }
        }
    }
}

extension CarScreen: CPInterfaceControllerDelegate {
    /// Closed by hand, the talk is over. Behind the map it goes on.
    nonisolated func templateDidDisappear(_ template: CPTemplate, animated: Bool) {
        MainActor.assumeIsolated {
            // Back in the list. Under the large talk it's still there.
            if let old = card?.template, template === old, !controller.templates.contains(old) {
                card = nil
                prepareOrb()
                showButtons()
            }
            guard template === voice?.template, isSeen, !isMoving else { return }
            voice = nil
            desk.line.hangUp()
        }
    }
}
