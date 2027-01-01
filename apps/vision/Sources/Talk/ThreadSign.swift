import Metal
import QuartzCore
import SwiftUI

/// The sign of the button to talk: the app's icon, whose two drops do what the thread in view does.
/// `Orb/SignCourse.swift` has the states and their times. The view hears of all that by itself, so no
/// key and no word has the bar made anew.
struct ThreadSign: UIViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var isCalm
    let shell: WebShell
    let places: AppPlaces?
    let words: SignWords

    func makeUIView(context: Context) -> SignView {
        let view = SignView(words: words) { [weak shell, weak places] in
            shell.map { SignPlay.Told(shell: $0, places: places) } ?? .init()
        }
        shell.talk.flight.meet(view)
        return view
    }

    func updateUIView(_ view: SignView, context: Context) { view.isCalm = isCalm }

    static func dismantleUIView(_ view: SignView, coordinator: ()) { view.stop() }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SignView, context: Context) -> CGSize? { SignView.room }
}

/// What VoiceOver says of the sign. Nobody else reads it.
@MainActor
@Observable
final class SignWords {
    fileprivate(set) var value = ""
}

extension View {
    /// By itself, so that only this is made anew when it changes.
    func says(_ words: SignWords) -> some View { modifier(SaysSign(words: words)) }
}

private struct SaysSign: ViewModifier {
    let words: SignWords

    func body(content: Content) -> some View { content.accessibilityValue(words.value) }
}

/// A bar makes a picture and a title of an ordinary button, and of any with a `Label`, and leaves out all
/// that moves. One with a style of its own it shows as it is, on the same glass. Apple Vision Pro's
/// ornaments show every button as it is.
struct SignButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).givesWay(configuration.isPressed, hasGround: false)
    }
}

extension SignPlay.Told {
    @MainActor
    init(shell: WebShell, places: AppPlaces?) {
        self.init()
        isTaken = shell.talk.call?.isLive == true || shell.talk.flight.trip != nil
        guard let thread = places == nil ? shell.thread : places?.thread,
            let conversation = shell.conversation.current, conversation.threadID == thread.threadID,
            conversation.phase == .ready
        else { return }
        threadID = thread.threadID
        news = conversation.signNews
        keys = shell.composer(at: .thread(thread)).keys.count
    }
}

extension Conversation {
    /// How far back a call may be that still runs: something was said since, or a picture came.
    private static let rowsBack = 4

    /// What the agent does right now. It doesn't work while it waits for the person.
    var signNews: SignCourse.News {
        var news = SignCourse.News()
        news.isWorking = working != nil
        for entry in entries.suffix(Self.rowsBack) {
            switch entry.row {
            case .run(let run):
                if news.isWorking { news.running.formUnion(run.calls.lazy.filter { $0.state == .running }.map(\.id)) }
                news.lastCall = run.calls.last?.id ?? news.lastCall
            case .activity(let activity) where news.isWorking && activity.title.segments.contains(where: \.isLive):
                // Such as work it gave to another.
                news.running.insert(activity.id)
                news.lastCall = activity.id
            default: break
            }
        }
        if news.isWorking, case .answer(let answer) = entries.last?.row, answer.isLive {
            (news.answer, news.written) = (answer.id, answer.text.source.utf8.count)
        }
        return news
    }
}

/// Draws the sign, and only while something in it moves.
final class SignView: UIView {
    /// As much as a button with the picture alone has: the bar is the same with either.
    #if targetEnvironment(macCatalyst)
        static let room = CGSize(width: 38, height: 36)
    #elseif os(visionOS)
        static let room = CGSize(width: SignDrops.pictureSide, height: SignDrops.pictureSide)
    #else
        static let room = CGSize(width: 40, height: 36)
    #endif
    /// Lying down, the drops need more than their picture.
    private static let side = 36.0
    /// How long it waits for the talk it was pressed for.
    private static let patience = 1.5

    /// With Reduce Motion each state is a still.
    var isCalm = false { didSet { if isCalm != oldValue { begin() } } }

    private let look: @MainActor () -> SignPlay.Told
    private let words: SignWords
    private let picture = UIImageView(image: UIImage(named: "TalkSign"))
    private let canvas = CAMetalLayer()
    private var painter: SignPainter?
    private var play = SignPlay(at: 0)
    private var link: CADisplayLink?
    private var waiting: Task<Void, Never>?
    /// Tells the last look from those before, which nobody waits for any more.
    private var looks = 0
    private var isOn = false
    private var pressed = -Double.infinity
    /// What the canvas has.
    private var drawn: SignPose?

    init(words: SignWords, look: @escaping @MainActor () -> SignPlay.Told) {
        (self.words, self.look) = (words, look)
        super.init(frame: CGRect(origin: .zero, size: Self.room))
        isUserInteractionEnabled = false
        canvas.isOpaque = false
        canvas.pixelFormat = SignPainter.format
        // The picture's, or its colours would be others on a wide display.
        canvas.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        canvas.isHidden = true
        layer.addSublayer(canvas)
        addSubview(picture)
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(appMoved), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code") }

    override var intrinsicContentSize: CGSize { Self.room }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = SignDrops.pictureSide
        picture.bounds.size = CGSize(width: side, height: side)
        picture.center = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = CGRect(x: bounds.midX - Self.side / 2, y: bounds.midY - Self.side / 2, width: Self.side, height: Self.side)
        CATransaction.commit()
    }

    // MARK: - Listening

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { begin() }
    }

    @objc private func appMoved(_ note: Notification) {
        if note.name == UIApplication.didEnterBackgroundNotification { stop() } else { begin() }
    }

    /// It's in view, and is what the thread is at once.
    private func begin() {
        guard window != nil, UIApplication.shared.applicationState != .background else { return }
        isOn = true
        drawn = nil
        play = SignPlay(look(), at: CACurrentMediaTime())
        listen()
    }

    func stop() {
        isOn = false
        looks += 1
        rest()
    }

    /// The talk's orb comes out of the icon, so it has to be that by then. Answers whether it's on its way.
    func goHome() -> Bool {
        guard isOn else { return false }
        let isHome = canvas.isHidden
        pressed = CACurrentMediaTime()
        listen()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            self?.listen()
        }
        return !isHome && !isCalm
    }

    private func listen() {
        guard isOn else { return }
        looks += 1
        let turn = looks
        var told = withObservationTracking(look) { [weak self] in
            // Whatever else changes at the same moment is in the next look, too.
            Task { @MainActor in if self?.looks == turn { self?.listen() } }
        }
        let time = CACurrentMediaTime()
        if time < pressed + Self.patience { told.isTaken = true }
        play.hear(told, at: time)
        go()
    }

    // MARK: - Drawing

    /// Draws for as long as something moves, and else waits until something may.
    private func go() {
        say()
        if isCalm { return stand() }
        guard play.rate > 0 || !play.isHome && drawn != pose(play.drops) else { return settle() }
        guard link == nil else { return }
        guard withPainter() else { return }
        waiting?.cancel()
        play.wake(at: CACurrentMediaTime())
        let link = CADisplayLink(target: Beat(self), selector: #selector(Beat.tick))
        self.link = link
        pace()
        link.add(to: .main, forMode: .common)
    }

    fileprivate func tick(_ link: CADisplayLink) {
        play.step(to: link.targetTimestamp)
        say()
        draw(play.drops)
        if play.rate == 0 { settle() } else { pace() }
    }

    private func pace() {
        let rate = max(15, play.rate)
        if link?.preferredFrameRateRange.preferred != rate {
            link?.preferredFrameRateRange = .init(minimum: 10, maximum: rate, preferred: rate)
        }
    }

    /// Without motion: one picture for each state.
    private func stand() {
        play.step(to: CACurrentMediaTime())
        say()
        if play.course.doing != .rest {
            guard withPainter() else { return }
            let still = SignDrops.still(of: play.course)
            if canvas.isHidden || drawn != pose(still) { draw(still) }
        }
        settle()
    }

    private func settle() {
        rest()
        if isCalm ? play.course.doing == .rest : play.isHome { show(canvas: false) }
        guard let next = play.next else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.01, next - CACurrentMediaTime())))
            guard !Task.isCancelled, let self else { return }
            self.play.wake(at: CACurrentMediaTime())
            self.go()
        }
    }

    private func rest() {
        link?.invalidate()
        link = nil
        waiting?.cancel()
        waiting = nil
    }

    private func say() {
        let value: String =
            switch play.course.doing {
            case .rest, .typing: ""
            case .thinking: "Thinking"
            case .calling: play.course.running == 1 ? "1 tool running" : "\(play.course.running) tools running"
            case .writing: "Writing"
            }
        if value != words.value { words.value = value }
    }

    /// Whether there's something to draw with. It's made when the first thread does something.
    private func withPainter() -> Bool {
        if painter != nil { return true }
        Task { [weak self] in
            guard let painter = await SignPainter.shared.value, let self, self.painter == nil else { return }
            self.painter = painter
            self.canvas.device = painter.device
            if self.isOn { self.go() }
        }
        return false
    }

    private var scale: Double {
        #if os(visionOS)
            // Windows there come closer.
            4
        #else
            max(1, traitCollection.displayScale)
        #endif
    }

    private func pose(_ drops: SignDrops) -> SignPose {
        drops.pose(side: (Self.side * scale).rounded(), points: Self.side)
    }

    private func draw(_ drops: SignDrops) {
        guard let painter else { return }
        let side = (Self.side * scale).rounded(), pose = pose(drops)
        if canvas.drawableSize.width != side {
            canvas.contentsScale = scale
            canvas.drawableSize = CGSize(width: side, height: side)
        }
        // The first comes in the same moment as the picture goes.
        let isFirst = canvas.isHidden
        canvas.presentsWithTransaction = isFirst
        guard let drawable = canvas.nextDrawable(),
            let buffer = painter.paint(pose, on: drawable.texture)
        else { return }
        drawn = pose
        if isFirst {
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
            show(canvas: true)
        } else {
            buffer.present(drawable)
            buffer.commit()
        }
    }

    private func show(canvas isShown: Bool) {
        guard canvas.isHidden == isShown else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.isHidden = !isShown
        picture.isHidden = isShown
        CATransaction.commit()
    }
}

/// A display link keeps whom it calls, and this lets go of the view.
@MainActor
private final class Beat: NSObject {
    private weak var view: SignView?

    init(_ view: SignView) { self.view = view }

    @objc func tick(_ link: CADisplayLink) {
        if let view { view.tick(link) } else { link.invalidate() }
    }
}

/// `Orb/Sign.metal`, one for all signs.
final class SignPainter: @unchecked Sendable {
    static let format = MTLPixelFormat.bgra8Unorm
    /// Nil where there's no Metal, and the sign stays the icon.
    static let shared = Task { await SignPainter() }

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    /// The same as `Pose` in the shader.
    private struct Numbers {
        let room: SIMD2<Float>
        let light, flow: SIMD4<Float>
    }

    private init?() async {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary()
        else { return nil }
        let look = MTLRenderPipelineDescriptor()
        look.vertexFunction = library.makeFunction(name: "signPlace")
        look.fragmentFunction = library.makeFunction(name: "signPicture")
        look.colorAttachments[0].pixelFormat = Self.format
        guard let pipeline = try? await device.makeRenderPipelineState(descriptor: look) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    /// Nothing of it is on its way yet.
    func paint(_ pose: SignPose, on texture: any MTLTexture) -> (any MTLCommandBuffer)? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return nil }
        var numbers = Numbers(room: pose.room, light: pose.light, flow: pose.flow)
        let drops = pose.drops + Array(repeating: .zero, count: SignPose.most - pose.drops.count)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&numbers, length: MemoryLayout<Numbers>.stride, index: 0)
        encoder.setFragmentBytes(&numbers, length: MemoryLayout<Numbers>.stride, index: 0)
        encoder.setFragmentBytes(drops, length: MemoryLayout<SIMD4<Float>>.stride * drops.count, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return buffer
    }
}
