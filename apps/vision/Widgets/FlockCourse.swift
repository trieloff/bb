#if os(iOS) && !targetEnvironment(macCatalyst)
    import SwiftUI
    import WidgetKit

    // What the Live Activity draws of how long everything takes. All of it is drawn in a
    // `Canvas`, as the widgets quit over a `GeometryReader` when iOS asks them for more
    // sizes than it shows.

    extension FlockNews {
        /// Whose line stands out. Small things aren't about how a coordinator does, and one
        /// that hasn't closed enough yet has no line: then it's the middle of all.
        var lead: Pace? {
            let own = front.flatMap { front in state.flock.first { Int($0.mark) == front.mark }?.pace }
            if let own, own.hasLine, undo != nil || entry?.kind != .loose { return own }
            var middle = state.paces.level(0.5)
            if undo == nil, entry?.kind == .stuck { middle.state = .waiting(.stuck) }
            return middle.hasLine ? middle : nil
        }

        /// Whether something is asked, or was just answered.
        var hasCard: Bool { undo != nil || entry != nil }
    }

    /// The Lock Screen's: every coordinator's line, from edge to edge behind the words. The
    /// line of the one that asks glows.
    struct FlockField: View {
        let news: FlockNews
        @Environment(\.self) private var environment
        /// Larger words take their room from the lines.
        @ScaledMetric(relativeTo: .callout) private var card = 77.0
        @ScaledMetric(relativeTo: .headline) private var header = 36.0

        var body: some View {
            let lead = news.hasCard ? news.lead : nil
            ZStack {
                Flock(
                    paces: news.state.paces.filter { $0.id != lead?.id }, strength: 0.3,
                    late: lead == nil ? 0.9 : 0.55, isWhole: true
                )
                .mask(fade(to: 0.14))
                if let lead {
                    Canvas { context, size in
                        guard size.width.isFinite else { return }
                        context.glow(lead, in: size, news.shade.resolve(in: environment))
                    }
                    .mask(fade(to: 0.25))
                }
            }
            .padding(.top, news.hasCard ? card : header)
            .padding(.bottom, 6)
            // In StandBy it's black all around, and lines may not end at the edge.
            .padding(.horizontal, environment.isActivityFullscreen ? 16 : -4)
            .opacity(news.isOld ? 0.5 : 1)
            .accessibilityElement()
            .accessibilityLabel("\(news.state.flock.count) coordinators, \(news.work)")
        }

        /// The counts stand on the lines.
        private func fade(to foot: Double) -> LinearGradient {
            LinearGradient(
                stops: [.init(color: .black, location: 0.5), .init(color: .black.opacity(foot), location: 0.9)],
                startPoint: .top, endPoint: .bottom)
        }
    }

    /// The Dynamic Island's: how long it takes most coordinators, as a band, and in it one
    /// line that ends in a dot today. It takes all the height there is, as so small only
    /// the way it goes can be seen, and where it lies in the band.
    struct FlockCourse: View {
        let news: FlockNews
        /// As small as a sign it has one point for every two days.
        var isSign = false
        /// Free below the lines, for what stands there.
        var foot = 2.5
        @Environment(\.self) private var environment

        private static let dot = 3.4

        var body: some View {
            Canvas { context, size in
                guard size.width > 12, size.height > foot + 8, size.width.isFinite else { return }
                let paces = news.state.paces
                let (low, high) = (sized(paces.level(0.15)), sized(paces.level(0.85)))
                let lead = news.lead.map(sized)
                let (scale, top) = scale(of: [low, high] + [lead].compactMap(\.self), in: size.height)
                let color = news.shade.dark
                let days = CGSize(width: size.width - Self.dot - 0.6, height: scale)
                var lines = context
                // Both close far below, as a hair of where they meet would show.
                lines.clip(to: Path(CGRect(origin: .zero, size: size)))
                lines.translateBy(x: 0, y: top)
                var band = high.course(in: days).closed(at: scale * 3)
                band.addPath(low.course(in: days).closed(at: scale * 3))
                lines.fill(
                    band, with: .color(.white.opacity(isSign ? 0.26 : 0.16)), style: .init(eoFill: true))
                guard let lead else { return }
                lines.draw(lead, in: days, color, width: isSign ? 2.6 : 2.8, fill: isSign ? 0 : 0.4)
                guard lead.state != .waiting(.stuck) else { return }
                let end = CGPoint(
                    x: days.width,
                    y: min(max(lead.end(in: scale) + top, Self.dot + 1), size.height - Self.dot - 1))
                context.fill(Path(around: end, Self.dot + 1.2), with: .color(.black))
                context.fill(Path(around: end, Self.dot), with: .color(color))
            }
            .accessibilityHidden(true)
        }

        private func sized(_ pace: Pace) -> Pace { isSign ? pace.byTwos : pace }

        /// How high all there could be would be, and how far up, for these to fill the
        /// height. Small differences stay small.
        private func scale(of paces: [Pace], in height: Double) -> (scale: Double, top: Double) {
            let places = paces.flatMap(\.hours).compactMap(\.self).map(Pace.height)
            guard let highest = places.min(), let lowest = places.max() else { return (height, 0) }
            let span = max(lowest - highest, 0.3)
            let first = (lowest + highest - span) / 2
            let scale = (height - 2.5 - foot) / span
            return (scale, 2.5 - first * scale)
        }
    }

    extension Path {
        fileprivate init(around center: CGPoint, _ radius: Double) {
            self.init(
                ellipseIn: CGRect(
                    x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
    }

    extension GraphicsContext {
        /// One coordinator's days. Those of one that stands still end early, and dots follow.
        func draw(_ pace: Pace, in days: CGSize, _ color: Color, width: Double, fill: Double = 0) {
            guard pace.hasLine else { return }
            let known = known(pace, days)
            let course = pace.course(in: known)
            if fill > 0 {
                self.fill(
                    course.closed(at: days.height),
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(fill), color.opacity(fill * 0.1)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: days.height)))
            }
            stroke(
                course, with: .color(color),
                style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            guard known.width < days.width else { return }
            let y = pace.end(in: days.height)
            stroke(
                Path {
                    $0.addLines([.init(x: known.width + width * 2.6, y: y), .init(x: days.width, y: y)])
                },
                with: .color(color),
                style: StrokeStyle(lineWidth: width + 0.4, lineCap: .round, dash: [0.1, width * 2.4]))
        }

        fileprivate func glow(_ pace: Pace, in days: CGSize, _ color: Color) {
            let course = pace.course(in: known(pace, days))
            // Blurred, iOS would have to keep it as a picture.
            for (width, opacity) in [(14.0, 0.06), (10, 0.1), (6.5, 0.16)] {
                stroke(
                    course, with: .color(color.opacity(opacity)),
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            draw(pace, in: days, color, width: 3)
        }

        private func known(_ pace: Pace, _ days: CGSize) -> CGSize {
            let isStuck = pace.state == .waiting(.stuck)
            return CGSize(
                width: days.width * (isStuck ? days.width < 60 ? 0.55 : 0.72 : 1), height: days.height)
        }
    }
#endif
