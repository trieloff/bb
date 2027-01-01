import SwiftUI

/// A thread on the wall of Work: its picture or its texture, what it's called, and while it
/// works how much it did since the person read it.
struct WorkTile: View {
    enum Size {
        /// Across the list.
        case wide
        case half
        case third

        var corner: Double { self == .third ? 16 : 20 }
        fileprivate var margin: Double { self == .third ? 8 : 12 }
        /// How far above the words the picture begins to fade.
        fileprivate func fade(isWorking: Bool) -> Double {
            self == .third ? 18 : isWorking ? 30 : 56
        }
    }

    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    /// Whom it works for.
    let place: String
    let opened: Set<String>
    let size: Size
    let height: Double
    /// How many lines of what it says there's room for.
    let lines: Int
    var isPinned = false
    var isSelected = false

    var body: some View {
        let board = model.board
        let state = WorkState(board: board, family: family, opened: opened)
        let thread = family.thread
        let cover = board.cover(of: thread)
        let words = state.words
        let isWorking = family.isWorking && !state.tellsAnswer
        let sinceRead = isWorking ? board.news.sinceRead[family.worker.id] : nil
        WallPicture(threadID: thread.id, cover: cover)
            .boxCorners(size.corner)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: isWorking ? 4 : 2) {
                    title(thread.title, lines: size == .wide && isWorking ? 1 : 2)
                    if isWorking {
                        if let sinceRead {
                            Effort(sinceRead: sinceRead, size: size, hasBars: hasBars, hue: cover.hue)
                        } else if board.news.countsSinceRead == nil {
                            // Nothing moves when it's known.
                            Effort(sinceRead: .none, size: size, hasBars: hasBars, hue: cover.hue).hidden()
                        }
                    } else if lines > 0, let words = words.map(board.told)?.nonEmpty {
                        Text(words).font(.subheadline).lineLimit(lines).opacity(0.9)
                    }
                }
                .inFront()
                .padding(size.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, size.fade(isWorking: isWorking))
                .background {
                    WallVeil(hue: cover.hue, hasPicture: !cover.own.isEmpty)
                        .clipShape(.rect(bottomLeadingRadius: size.corner, bottomTrailingRadius: size.corner, style: .continuous))
                        .inFront(2)
                }
                .foregroundStyle(.white)
            }
            .overlay(alignment: .topTrailing) {
                if let stop = state.stop {
                    StopSign(kind: stop.kind).inFront().padding(8)
                } else if family.isUnread {
                    NewsMark().inFront().padding(11)
                } else if isWorking {
                    WorkingTime(time: state.workingTime, hue: cover.hue).inFront().padding(size == .third ? 6 : 8)
                }
            }
            .overlay(alignment: .topLeading) { if isPinned { PinMark().inFront().padding(8) } }
            .frame(height: height)
            .clipShape(shape)
            .glowsInFront(in: shape)
            .overlay { if isSelected { shape.strokeBorder(Shade.link, lineWidth: 3).inFront(3) } }
            .environment(\.colorScheme, .dark)
            .learnsNames(in: words)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(thread.title)
            .accessibilityValue(
                state.spoken(words.map(board.told), at: place, [sinceRead?.spoken].compactMap(\.self)))
            .task(id: Need(id: state.subject.id, date: state.subject.attentionAt, isOn: !state.tellsStep)) {
                if !state.tellsStep { await board.news.readAnswer(of: state.subject) }
            }
            // Only once it's known that the server has none.
            .task(id: Need(id: thread.id, date: thread.attentionAt, isOn: board.covers.isMissing)) {
                await board.findPicture(of: thread)
            }
    }

    private struct Need: Equatable {
        let id: String
        let date: Date
        let isOn: Bool
    }

    /// Of those at work the small ones did little, but a pinned one is small whatever it did.
    private var hasBars: Bool { isPinned || size != .third }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size.corner, style: .continuous) }

    private func title(_ title: String, lines: Int) -> some View {
        Text(title)
            .font((size == .wide ? Font.title3 : size == .half ? .subheadline : .footnote).bold())
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
    }
}

/// A thread's last picture, or its texture if it has none.
struct WallPicture: View {
    let threadID: String
    let cover: Cover

    var body: some View {
        let colours = SkyColours(hue: cover.hue)
        GeometryReader { proxy in
            if let hash = cover.own.first?.hash {
                CoverPicture(hash: hash, size: proxy.size, ground: colours.hills[2].dark).id(hash)
            } else {
                Hill(threadID: threadID, colours: colours)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Words stand on the thread's own dark, not on grey.
private struct WallVeil: View {
    let hue: Int
    let hasPicture: Bool

    var body: some View {
        let dark = Color.wallDark(hue)
        // A texture is dark by itself.
        let share = hasPicture ? 1 : 0.42
        LinearGradient(
            stops: [(0, 0), (0.25, 0.45), (0.55, 0.86), (1, 0.95)].map {
                .init(color: dark.opacity($0.1 * share), location: $0.0)
            }, startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    fileprivate static func wallDark(_ hue: Int) -> Color {
        Color(lightness: 0.17, chroma: 0.035, hue: Double(hue))
    }
}

// MARK: - Signs

private struct WorkingTime: View {
    let time: String
    let hue: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: AppTab.work.symbol).symbolVariant(.fill).imageScale(.small)
            Text(time).monospacedDigit()
        }
        .font(.footnote)
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Color.wallDark(hue).opacity(0.7), in: .capsule)
    }
}

/// What the thread wants from the person, as on a project's card.
private struct StopSign: View {
    @ScaledMetric(relativeTo: .caption) private var side = 24.0
    let kind: Attention.Entry.Kind

    var body: some View {
        Image(systemName: kind.bareSymbol)
            .font(.system(size: side * 0.5, weight: .heavy))
            .foregroundStyle(kind.tone.words)
            .frame(width: side, height: side)
            .background(kind.tone.ground, in: .circle)
    }
}

private struct NewsMark: View {
    @ScaledMetric(relativeTo: .headline) private var side = 10.0

    var body: some View {
        Circle().fill(NewsSign.onPicture)
            .frame(width: side, height: side)
            .padding(2)
            .background(.white, in: .circle)
    }
}

private struct PinMark: View {
    @ScaledMetric(relativeTo: .caption) private var side = 24.0

    var body: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: side * 0.46))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(NewsSign.onPicture, in: .circle)
    }
}

extension NewsSign {
    /// The same in light and dark, on white or below it.
    fileprivate static let onPicture = Color(hex: 0x0B5E9B)
}

// MARK: - How much it did

/// Lines, commits and calls, and below them when it was busy since the person read it.
private struct Effort: View {
    let sinceRead: SinceRead
    let size: WorkTile.Size
    let hasBars: Bool
    let hue: Int

    var body: some View {
        if !hasBars {
            calls.font(.footnote).monospacedDigit().lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    if size != .third { figures(hasCommits: true) }
                    figures(hasCommits: false)
                    calls
                }
                .font(.footnote)
                .monospacedDigit()
                .lineLimit(1)
                BusyBars(sinceRead: sinceRead, hue: hue)
            }
        }
    }

    private func figures(hasCommits: Bool) -> some View {
        HStack(spacing: 8) {
            if let work = sinceRead.work, work.added + work.removed > 0 {
                HStack(spacing: 4) {
                    Text("+\(work.added.formatted(Self.short))").foregroundStyle(Color(hex: 0x86EB95))
                    Text("−\(work.removed.formatted(Self.short))").foregroundStyle(Color(hex: 0xFFA59C))
                }
            }
            if hasCommits, let commits = sinceRead.work?.commits, commits > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.trianglehead.branch").imageScale(.small)
                    Text(commits, format: .number)
                }
            }
            Spacer(minLength: 0)
            calls
        }
    }

    private var calls: some View {
        HStack(spacing: 3) {
            Image(systemName: "apple.terminal").imageScale(.small)
            Text(sinceRead.calls, format: Self.short)
        }
        .opacity(0.85)
    }

    private static let short = IntegerFormatStyle<Int>.number.notation(.compactName)
}

/// A bar for each stretch of the time since, as high as it was busy, and a dot for a quiet one.
private struct BusyBars: View {
    @ScaledMetric(relativeTo: .footnote) private var height = 22.0
    let sinceRead: SinceRead
    let hue: Int

    var body: some View {
        let colour = Color(lightness: 0.84, chroma: 0.12, hue: Double(hue))
        Canvas { context, size in
            let bars = sinceRead.bars(size.width > 230 ? 60 : 30)
            guard !bars.isEmpty else { return }
            let step = size.width / Double(bars.count)
            let width = step * 0.6
            // One call alone isn't a busy time.
            let most = Double(max(3, bars.max() ?? 0))
            for (index, count) in bars.enumerated() {
                let high =
                    count == 0 ? min(width, 3) : max(width, 5, size.height * (Double(count) / most).squareRoot())
                let bar = CGRect(
                    x: Double(index) * step, y: size.height - high, width: width, height: high)
                context.fill(
                    Path(roundedRect: bar, cornerRadius: min(width, high) / 2),
                    with: .color(count == 0 ? .white.opacity(0.28) : colour))
            }
        }
        .frame(height: height)
    }
}

extension SinceRead {
    /// As tall as any.
    fileprivate static let none = SinceRead(threadId: "", calls: 0, bars: [], work: nil)
}
