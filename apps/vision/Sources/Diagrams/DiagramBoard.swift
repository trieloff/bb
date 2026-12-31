import SwiftUI
import UIKit

/// What in a diagram is lit up, to write a note on it.
enum DiagramPick: Equatable {
    case part(Int)
    case whole
}

/// A numbered mark where a note is.
struct DiagramMark: Equatable {
    let number: Int
    let pick: DiagramPick
}

/// What keys and buttons have the board do.
@MainActor
final class DiagramHand {
    fileprivate(set) weak var board: DiagramBoard?

    func zoom(by factor: Double) { board?.zoom(by: factor) }
    func showAll() { board?.showAll(animated: true) }
}

struct DiagramBoardView: UIViewRepresentable {
    let diagram: Diagram
    let look: DiagramLook
    let accent: UIColor
    let pick: DiagramPick?
    let marks: [DiagramMark]
    /// What bars take, and what's left of it in view while the keyboard is there.
    let rest, clear: UIEdgeInsets
    let hand: DiagramHand
    let onPick: (DiagramPick?) -> Void
    /// Whether somebody has gone closer, or elsewhere in it.
    let onZoom: (Bool) -> Void

    func makeUIView(context: Context) -> DiagramBoard {
        let board = DiagramBoard()
        hand.board = board
        return board
    }

    func updateUIView(_ board: DiagramBoard, context: Context) {
        (board.onPick, board.onZoom) = (onPick, onZoom)
        board.show(diagram, look)
        board.accent = accent
        board.lay(rest: rest, clear: clear)
        board.light(pick, marks)
    }
}

/// A diagram on paper without an edge. All of it fits at first. Fingers, a trackpad and keys go
/// closer and around, and a tap picks a part.
final class DiagramBoard: UIView, UIScrollViewDelegate {
    var onPick: (DiagramPick?) -> Void = { _ in }
    var onZoom: (Bool) -> Void = { _ in }
    var accent = UIColor.tintColor { didSet { if accent != oldValue { colour() } } }

    private let scroll = Around()
    /// As large as the diagram in its own units, which the scroll view makes larger.
    private let sheet = UIView()
    /// All of it at once, for where the sharp one isn't painted yet.
    private let rough = UIImageView()
    /// What's in view and a little around it, painted for the size it's at. A `CATiledLayer` would do
    /// the same, but its thread commits whatever else has changed in the app, such as the keyboard,
    /// and UIKit ends the app for that.
    private let sharp = UIImageView()
    /// What of the sheet that has, and how sharp.
    private var sharpness: (box: CGRect, scale: Double)?
    private var sharpening: Task<Void, Never>?
    private let glow = CAShapeLayer()
    private var signs: [Sign] = []

    private var diagram: Diagram?
    private var look: DiagramLook?
    private var pick: DiagramPick?
    /// What's picked, by its name: in the next diagram the same part may have another number.
    private var picked: DiagramNotes.Note.ID?
    private var marks: [DiagramMark] = []
    private var (rest, clear) = (UIEdgeInsets.zero, UIEdgeInsets.zero)
    /// The room it was fitted into last.
    private var room = CGRect.zero
    private var wasAway = false
    /// Whether all of it shows, and nobody has moved it since.
    private var isHome = true
    /// Whether what's picked is kept in view as the keyboard comes. Only until the person moves it.
    private var follows = false
    private var needsReveal = false
    /// What was in the middle before the window began to change, until it's moved again.
    private var held: Outlook?
    /// Whether it's moved from here. Any other move is the person's.
    private var isOwn = false
    private var animator: UIViewPropertyAnimator?
    /// Whether all of it is to show once the last finger is off.
    private var wantsAll = false
    private var painting: Task<Void, Never>?

    /// A point of the diagram's plane in the middle, at that size.
    private struct Outlook {
        var point: CGPoint
        let scale: Double
    }

    /// Free beside it while all of it shows, and for the row below it.
    private static let (margin, row) = (20.0, 64.0)
    /// How large it's shown at most by itself: a small one isn't blown up.
    private static let largest = 2.0
    #if os(visionOS)
        static let reach = 30.0
    #else
        static let reach = 22.0
    #endif

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        scroll.delegate = self
        (scroll.showsHorizontalScrollIndicator, scroll.showsVerticalScrollIndicator) = (false, false)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        scroll.scrollsToTop = false
        scroll.isAway = { [weak self] in self.map { $0.isAway || $0.pick != nil } ?? false }
        addSubview(scroll)
        scroll.addSubview(sheet)
        sheet.addSubview(rough)
        sheet.addSubview(sharp)
        glow.zPosition = 1
        glow.lineJoin = .round
        sheet.layer.addSublayer(glow)
        let twice = UITapGestureRecognizer(target: self, action: #selector(tapTwice))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tapOnce))
        once.require(toFail: twice)
        let touch = Touch(target: nil, action: nil)
        touch.act = { [weak self] in self?.touched() }
        [twice, once, touch].forEach(addGestureRecognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    // MARK: - What it shows

    func show(_ diagram: Diagram, _ look: DiagramLook) {
        guard diagram != self.diagram || look != self.look else { return }
        let isSameSize = diagram.box.size == self.diagram?.box.size
        if !isSameSize { stop() }
        let last = isHome || room.isEmpty ? nil : held ?? middle
        (self.diagram, self.look) = (diagram, look)
        backgroundColor = UIColor(cgColor: look.ink.colour(.paper))
        if !isSameSize {
            own {
                (scroll.minimumZoomScale, scroll.maximumZoomScale) = (1, 1)
                scroll.zoomScale = 1
                sheet.frame = CGRect(origin: .zero, size: diagram.box.size)
                scroll.contentSize = diagram.box.size
            }
            if let last {
                fit()
                lookAgain(as: last)
            } else {
                (room, isHome) = (.zero, true)
                setNeedsLayout()
            }
        }
        paint()
        refreshElements()
        colour()
    }

    private func paint() {
        guard let diagram, let look else { return }
        sharpening?.cancel()
        (sharpening, sharpness) = (nil, nil)
        painting?.cancel()
        painting = Task { [weak self] in
            // Enough for a first look, and little to hold.
            let scale = min(3, 1600 / max(diagram.box.width, diagram.box.height))
            let picture = await diagram.picture(in: diagram.box.size, scale: scale, look)
            guard !Task.isCancelled, let self else { return }
            rough.image = picture
            // A picture has whole pixels, which may be a bit more than there's to see.
            rough.frame = CGRect(origin: .zero, size: picture.size)
            // That of another look, or of another diagram, goes with it.
            if sharpness == nil { sharp.image = nil }
            sharpen()
        }
    }

    /// The most pixels it takes: about two of the largest screens.
    private static let mostPixels = 24_000_000.0

    /// Paints what's in view, if that isn't there yet, and again if one has gone on meanwhile.
    private func sharpen() {
        guard sharpening == nil, !scroll.isZooming, !scroll.isZoomBouncing, !room.isEmpty, let diagram, let look else { return }
        let seen = convert(bounds, to: sheet).intersection(sheet.bounds)
        let scale = scroll.zoomScale * traitCollection.displayScale
        guard !seen.isEmpty, scale > 0 else { return }
        if let sharpness, abs(sharpness.scale - scale) < 0.001, sharpness.box.insetBy(dx: -0.5, dy: -0.5).contains(seen) { return }
        var box = seen.insetBy(dx: -seen.width / 3, dy: -seen.height / 3).intersection(sheet.bounds)
        if box.width * box.height * scale * scale > Self.mostPixels { box = seen }
        // On whole pixels, so that it lies exactly on the rough one.
        box.origin = CGPoint(x: (box.minX * scale).rounded(.down) / scale, y: (box.minY * scale).rounded(.down) / scale)
        sharpening = Task { [weak self] in
            let picture = await diagram.picture(
                of: box.offsetBy(dx: diagram.box.minX, dy: diagram.box.minY), scale: scale, look)
            guard !Task.isCancelled, let self else { return }
            sharpening = nil
            sharpness = (box, scale)
            sharp.image = picture
            sharp.frame = CGRect(origin: box.origin, size: picture.size)
            sharpen()
        }
    }

    func light(_ pick: DiagramPick?, _ marks: [DiagramMark]) {
        guard pick != self.pick || marks != self.marks else { return }
        let picked = pick.flatMap { box(of: $0) == nil ? nil : diagram?.id(of: $0) }
        let isAnother = picked != self.picked
        (self.pick, self.picked, self.marks) = (pick, picked, marks)
        colour()
        guard isAnother else { return }
        follows = picked != nil
        if follows {
            (needsReveal, held) = (true, nil)
            setNeedsLayout()
        } else if isHome, !room.isEmpty {
            // Back from where the keyboard had it.
            showAll(animated: true)
        }
    }

    private func colour() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.path = pick.flatMap(outline)
        glow.strokeColor = accent.cgColor
        glow.fillColor = isLine ? nil : accent.withAlphaComponent(0.14).cgColor
        glow.lineWidth = 3 / scroll.zoomScale
        glow.contentsScale = traitCollection.displayScale * max(1, scroll.zoomScale)
        CATransaction.commit()
        while signs.count > marks.count { signs.removeLast().removeFromSuperview() }
        while signs.count < marks.count {
            let sign = Sign()
            signs.append(sign)
            addSubview(sign)
        }
        for (sign, mark) in zip(signs, marks) { sign.say(mark.number) }
        place()
        sharpen()
    }

    private var isLine: Bool {
        guard case .part(let index) = pick, let diagram, diagram.parts.indices.contains(index) else { return false }
        return diagram.parts[index].kind == .line
    }

    /// Around a part, as it's drawn.
    private func outline(_ pick: DiagramPick) -> CGPath? {
        guard let diagram else { return nil }
        let path = CGMutablePath()
        switch pick {
        case .whole: path.addRoundedRect(in: diagram.box, cornerWidth: 8, cornerHeight: 8)
        case .part(let index):
            guard diagram.parts.indices.contains(index) else { return nil }
            for index in diagram.together(with: index) {
                let part = diagram.parts[index]
                if part.kind == .line {
                    path.addLines(between: part.points)
                    continue
                }
                let shapes = diagram.shapes.compactMap { shape -> CGPath? in
                    guard shape.part == index, case .path(let path, _) = shape.form else { return nil }
                    return path
                }
                // The first is all around it, and the others are within.
                if let first = shapes.first {
                    path.addPath(first)
                } else {
                    path.addRoundedRect(in: part.box, cornerWidth: 0, cornerHeight: 0)
                }
            }
        }
        var origin = CGAffineTransform(translationX: -diagram.box.minX, y: -diagram.box.minY)
        return path.copy(using: &origin)
    }

    // MARK: - Where things are

    private func onScreen(_ box: CGRect) -> CGRect {
        guard let diagram else { return .zero }
        return convert(box.offsetBy(dx: -diagram.box.minX, dy: -diagram.box.minY), from: sheet)
    }

    private func box(of pick: DiagramPick) -> CGRect? {
        guard let diagram else { return nil }
        guard case .part(let index) = pick else { return diagram.box }
        return diagram.parts.indices.contains(index) ? diagram.parts[index].box : nil
    }

    private func spot(of pick: DiagramPick) -> CGPoint? {
        guard let diagram, let box = box(of: pick) else { return nil }
        if case .part(let index) = pick, diagram.parts[index].kind == .line {
            let middle = diagram.parts[index].points.middle ?? CGPoint(x: box.midX, y: box.midY)
            return onScreen(CGRect(origin: middle, size: .zero)).origin
        }
        let place = onScreen(box)
        return CGPoint(x: place.maxX, y: place.minY)
    }

    /// The marks keep their size, however close one is.
    private func place() {
        for (sign, mark) in zip(signs, marks) {
            let spot = spot(of: mark.pick)
            sign.isHidden = spot == nil
            if let spot { sign.center = spot }
        }
    }

    // MARK: - Around and closer

    private var isCloser: Bool { scroll.zoomScale > scroll.minimumZoomScale * 1.01 }
    /// Whether a move is for looking around in it.
    private var isAway: Bool { isCloser || !isHome }

    func lay(rest: UIEdgeInsets, clear: UIEdgeInsets) {
        guard rest != self.rest || clear != self.clear else { return }
        if clear != self.clear { needsReveal = true }
        (self.rest, self.clear) = (rest, clear)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard diagram != nil, bounds.width > 0, bounds.height > 0 else { return }
        let next = bounds.inset(by: rest).inset(
            by: UIEdgeInsets(top: Self.margin, left: Self.margin, bottom: Self.margin + Self.row, right: Self.margin))
        guard next.width > 20, next.height > 20 else { return }
        if next != room || scroll.frame != bounds {
            stop()
            let isResized = scroll.frame.size != bounds.size
            let last = isHome || room.isEmpty ? nil : held ?? middle
            room = next
            own {
                scroll.frame = bounds
                fit()
                // Whatever is in it can come to the middle.
                scroll.contentInset = UIEdgeInsets(
                    top: bounds.height / 2, left: bounds.width / 2, bottom: bounds.height / 2, right: bounds.width / 2)
            }
            // A bar that comes or goes isn't a reason to move what somebody looks at.
            if let last {
                if isResized {
                    lookAgain(as: last)
                    held = last
                }
            } else {
                showAll(animated: false)
                needsReveal = true
            }
            place()
        }
        if needsReveal {
            needsReveal = false
            if follows { reveal() }
        }
    }

    private func fit() {
        guard let diagram, !room.isEmpty else { return }
        let fit = min(room.width / diagram.box.width, room.height / diagram.box.height, Self.largest)
        (scroll.minimumZoomScale, scroll.maximumZoomScale) = (fit, max(fit * 6, 5))
    }

    /// What's in the middle now.
    private var middle: Outlook? {
        guard let diagram else { return nil }
        let point = scroll.convert(scroll.bounds.middle, to: sheet)
        return Outlook(
            point: CGPoint(x: point.x + diagram.box.minX, y: point.y + diagram.box.minY), scale: scroll.zoomScale)
    }

    /// About the same as before, in a window or a diagram of another size.
    private func lookAgain(as last: Outlook) {
        guard let diagram else { return }
        let scale = min(scroll.maximumZoomScale, last.scale)
        guard scale > scroll.minimumZoomScale * 1.01 else {
            return put(scroll.minimumZoomScale, sheet.bounds.middle, at: room.middle)
        }
        let point = CGPoint(
            x: min(max(last.point.x - diagram.box.minX, 0), diagram.box.width),
            y: min(max(last.point.y - diagram.box.minY, 0), diagram.box.height))
        put(scale, point, at: bounds.middle)
    }

    func showAll(animated: Bool) {
        isHome = true
        move(to: scroll.minimumZoomScale, sheet.bounds.middle, at: room.middle, animated: animated)
    }

    func zoom(by factor: Double) {
        stop()
        let middle = bounds.inset(by: clear).middle
        let scale = min(scroll.maximumZoomScale, scroll.zoomScale * factor)
        taken()
        guard scale > scroll.minimumZoomScale * 1.01 else { return showAll(animated: true) }
        move(to: scale, convert(middle, to: sheet), at: middle, animated: true)
    }

    /// Whatever isn't the person's own move goes through here.
    private func own(_ change: () -> Void) {
        let was = isOwn
        isOwn = true
        change()
        isOwn = was
    }

    /// Has a point of the sheet at one of the screen, at that size.
    private func put(_ scale: Double, _ point: CGPoint, at place: CGPoint) {
        own {
            scroll.zoomScale = scale
            scroll.contentOffset = CGPoint(x: point.x * scale - place.x, y: point.y * scale - place.y)
        }
        tellZoom()
        self.place()
    }

    private func move(to scale: Double, _ point: CGPoint, at place: CGPoint, animated: Bool) {
        stop()
        held = nil
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            put(scale, point, at: place)
            return colour()
        }
        let animator = UIViewPropertyAnimator(duration: 0.3, curve: .easeInOut) { [self] in put(scale, point, at: place) }
        animator.addCompletion { [weak self] _ in
            self?.animator = nil
            self?.colour()
        }
        self.animator = animator
        animator.startAnimation()
    }

    /// Ends a move of its own where it is.
    private func stop() {
        guard let animator else { return }
        self.animator = nil
        own {
            animator.stopAnimation(true)
            // That has gone ahead to where the move was to end.
            let offset = scroll.contentOffset
            scroll.contentSize = sheet.frame.size
            scroll.contentOffset = offset
        }
        place()
        colour()
    }

    /// The person has it now: nothing moves it until another part is picked.
    private func taken() {
        (follows, isHome, held) = (false, false, nil)
        tellZoom()
    }

    private func touched() {
        guard animator != nil else { return }
        stop()
        taken()
    }

    /// Brings what a note is about into what the keyboard leaves in view.
    private func reveal() {
        guard !room.isEmpty, let pick, let box = box(of: pick) else { return }
        stop()
        let (own, free) = (onScreen(box), bounds.inset(by: clear).insetBy(dx: 12, dy: 12))
        guard free.width > 0, free.height > 0, !free.contains(own) else { return }
        func shift(_ from: Double, _ to: Double, _ low: Double, _ high: Double) -> Double {
            // One that's larger begins where it begins.
            if to - from > high - low { return from - low }
            return from < low ? from - low : to > high ? to - high : 0
        }
        let place = CGPoint(
            x: own.minX - shift(own.minX, own.maxX, free.minX, free.maxX),
            y: own.minY - shift(own.minY, own.maxY, free.minY, free.maxY))
        move(to: scroll.zoomScale, convert(own.origin, to: sheet), at: place, animated: true)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { sheet }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        stop()
        taken()
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        stop()
        taken()
        wantsAll = false
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if !isOwn {
            stop()
            taken()
        }
        place()
        sharpen()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !isOwn {
            stop()
            taken()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.lineWidth = 3 / scroll.zoomScale
        CATransaction.commit()
        place()
        tellZoom()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        colour()
        wantsAll = !isCloser
        showsAllOnceFree()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { showsAllOnceFree() }

    /// One of two fingers may still be down, and moves it.
    private func showsAllOnceFree() {
        guard wantsAll, !scroll.isDragging || scroll.isDecelerating else { return }
        wantsAll = false
        if !isCloser { showAll(animated: true) }
    }

    private func tellZoom() {
        guard wasAway != isAway else { return }
        wasAway = isAway
        // SwiftUI may be asking for this very change.
        Task { [onZoom, wasAway] in onZoom(wasAway) }
    }

    // MARK: - Fingers

    /// The part, or the mark of a note, at a place on the screen.
    func pick(at point: CGPoint) -> DiagramPick? {
        guard let diagram else { return nil }
        let mark = Array(zip(signs, marks)).last { sign, _ in
            !sign.isHidden && hypot(sign.center.x - point.x, sign.center.y - point.y) <= Self.reach
        }
        if let mark { return mark.1.pick }
        let place = convert(point, to: sheet)
        return diagram.part(
            at: CGPoint(x: place.x + diagram.box.minX, y: place.y + diagram.box.minY), reach: Self.reach / scroll.zoomScale
        ).map(DiagramPick.part)
    }

    @objc private func tapOnce(_ gesture: UITapGestureRecognizer) { onPick(pick(at: gesture.location(in: self))) }

    @objc private func tapTwice(_ gesture: UITapGestureRecognizer) {
        stop()
        taken()
        guard !isCloser else { return showAll(animated: true) }
        let point = gesture.location(in: self)
        move(
            to: min(scroll.maximumZoomScale, max(scroll.minimumZoomScale * 2.5, 1.5)), convert(point, to: sheet),
            at: bounds.inset(by: rest).middle, animated: true)
    }

    // MARK: - VoiceOver

    private func refreshElements() {
        guard let diagram else { return }
        var known: Set<String> = []
        accessibilityElements = diagram.parts.indices.filter { index in
            // One line may be two.
            let part = diagram.parts[index]
            return part.kind != .line || known.insert(part.on).inserted
        }.map { index in
            let element = Element(accessibilityContainer: self)
            element.accessibilityLabel = diagram.parts[index].on
            element.accessibilityTraits = .button
            element.place = { [weak self] in
                guard let self else { return .zero }
                // A line that goes straight across would have no height.
                let own = onScreen(diagram.parts[index].box)
                return UIAccessibility.convertToScreenCoordinates(
                    own.insetBy(dx: min(0, (own.width - 24) / 2), dy: min(0, (own.height - 24) / 2)), in: self)
            }
            element.value = { [weak self] in
                self?.marks.first { $0.pick == .part(index) }.map { "Note \($0.number)" }
            }
            element.act = { [weak self] in self?.onPick(.part(index)) }
            return element
        }
    }

    private final class Element: UIAccessibilityElement {
        var place: () -> CGRect = { .zero }
        var act: () -> Void = {}
        var value: () -> String? = { nil }

        override var accessibilityValue: String? {
            get { value() }
            set {}
        }

        override var accessibilityFrame: CGRect {
            get { place() }
            set {}
        }

        override func accessibilityActivate() -> Bool {
            act()
            return true
        }
    }
}

/// Moves around only once somebody has gone closer or writes a note: until then a move is for what's around it, such
/// as to put it away. On a Mac nothing is put away so.
private final class Around: UIScrollView {
    var isAway: () -> Bool = { true }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        #if !targetEnvironment(macCatalyst)
            if gesture === panGestureRecognizer, !isAway() { return false }
        #endif
        return super.gestureRecognizerShouldBegin(gesture)
    }
}

/// Says that a finger is down, and leaves it to the others.
private final class Touch: UIGestureRecognizer {
    var act: () -> Void = {}

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        act()
        state = .failed
    }
}

/// The number of a note.
private final class Sign: UIView {
    private let words = UILabel()
    private static let side = 22.0

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isUserInteractionEnabled = false
        words.frame = bounds
        words.textAlignment = .center
        words.font = .systemFont(ofSize: 13, weight: .bold)
        words.textColor = .white
        words.adjustsFontSizeToFitWidth = true
        addSubview(words)
        layer.cornerRadius = Self.side / 2
        layer.borderWidth = 1.5
        layer.borderColor = UIColor.white.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    func say(_ number: Int) {
        words.text = String(number)
        backgroundColor = UIColor(Shade.suggestion.color(in: .light))
    }
}

extension CGRect {
    fileprivate var middle: CGPoint { CGPoint(x: midX, y: midY) }
}
