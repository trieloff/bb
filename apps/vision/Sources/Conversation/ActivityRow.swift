import SwiftUI

/// What went on, in one line that opens to show more.
struct ActivityRow: View {
    @Environment(Conversation.self) private var conversation
    let activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if activity.isExpandable {
                Button {
                    conversation.setOpen(activity.id, !activity.isOpen)
                } label: {
                    header.contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(activity.isOpen ? "Expanded" : "Collapsed")
            } else {
                header
            }
            if activity.isOpen { inside }
        }
        .comesIntoView(activity.isOpen)
    }

    private var header: some View {
        TitleLine(
            title: activity.title, symbol: PageMenuIcon.symbol(for: activity.glyph),
            tint: activity.tint?.color, isOpen: activity.isExpandable ? activity.isOpen : nil,
            isQuiet: activity.isQuiet)
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: 8) {
            if activity.load == .more || activity.load == .loadingMore {
                Button("Earlier steps") { conversation.loadDetail(activity.id) }
                    .font(.footnote)
                    .disabled(activity.load == .loadingMore)
            }
            ForEach(Array(activity.bodies.enumerated()), id: \.offset) { _, content in
                ActivityContent(content: content)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(activity.children.enumerated()), id: \.element.id) { index, row in
                    TimelineRowView(row: row)
                        .padding(.top, index > 0 ? row.gap(after: activity.children[index - 1]) : 0)
                }
            }
            switch activity.load {
            case .loading:
                ProgressView().controlSize(.small)
            case .failed:
                Button("Couldn't load. Try again", systemImage: "arrow.clockwise") {
                    conversation.loadDetail(activity.id)
                }
                .font(.footnote)
            case .more, .loadingMore, nil:
                EmptyView()
            }
        }
        .insetColumn(by: 14)
        // The strips in it go over the line.
        .background(alignment: .leading) {
            if activity.isGroup { Capsule().fill(.quaternary).frame(width: 2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The line that says what was done, and how it went.
struct TitleLine: View {
    @Environment(AppModel.self) private var model: AppModel?
    let title: TimelineTitle
    var symbol: String?
    var tint: Color?
    /// Nil for one with nothing more to show.
    var isOpen: Bool?
    var isQuiet = false

    #if os(visionOS)
        private nonisolated static let height = Reach.hand
    #else
        private nonisolated static let height = 34.0
    #endif

    /// What's free above and below its words.
    nonisolated static let slack = (height - 20) / 2

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol {
                Image(sign: symbol)
                    .font(.footnote)
                    .foregroundStyle(tint ?? .secondary)
                    .frame(minWidth: 18)
                    .accessibilityHidden(true)
            }
            words
                .modifier(Pulsing(isOn: title.segments.contains(where: \.isLive)))
                .learnsNames(in: title.plain)
            ForEach(Array(title.notes.enumerated()), id: \.offset) { _, note in
                NoteText(note: note)
            }
            if let isOpen {
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .lineLimit(isOpen == true ? 4 : 1)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .combine)
    }

    private var words: Text {
        let text = title.segments.enumerated().reduce(into: AttributedString()) { text, part in
            if part.offset > 0 { text += AttributedString(" ") }
            let said = part.element.text
            var segment = AttributedString(model?.board.told(said) ?? said)
            segment.foregroundColor = colour(of: part.element)
            if part.element.isStrong { segment.inlinePresentationIntent = .stronglyEmphasized }
            text += segment
        }
        return Text(text).foregroundStyle(Shade.softWords)
    }

    /// Nil for the soft grey.
    private func colour(of segment: TimelineTitle.Segment) -> Color? {
        if title.tone == .warning { return .orange }
        return segment.isStrong && !isQuiet && segment.accent == nil ? .primary : nil
    }
}

private struct NoteText: View {
    let note: TimelineTitle.Note

    var body: some View {
        switch note {
        case .text(let text, let isBad):
            Text(text).foregroundStyle(isBad ? AnyShapeStyle(.red) : AnyShapeStyle(Shade.softWords))
        case .since(let date):
            Text(date, style: .timer).monospacedDigit().foregroundStyle(Shade.softWords)
                .accessibilityLabel("since \(date.when(from: .now, in: .sentence))")
        case .diff(let added, let removed):
            HStack(spacing: 4) {
                if added > 0 { Text(verbatim: "+\(added)").foregroundStyle(.green) }
                if removed > 0 { Text(verbatim: "−\(removed)").foregroundStyle(.red) }
            }
            .monospacedDigit()
        }
    }
}

/// Breathes while something goes on.
struct Pulsing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn, !reducesMotion {
            content.phaseAnimator([1, 0.45]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.9) }
            // Or it would glide after its row whenever something above that grows.
            .geometryGroup()
        } else {
            content
        }
    }
}

extension Activity.Tint {
    var color: Color {
        let light = UIColor(hex: light), dark = UIColor(hex: dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

extension UIColor {
    /// Grey for a colour it can't read.
    fileprivate convenience init(hex: String) {
        let digits = hex.drop { $0 == "#" }
        guard digits.count == 6, let value = Int(digits, radix: 16) else {
            self.init(white: 0.55, alpha: 1)
            return
        }
        self.init(
            red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
            blue: Double(value & 255) / 255, alpha: 1)
    }
}
