import SwiftUI

enum DetailsShape {
    #if targetEnvironment(macCatalyst)
        static let radius = 10.0
    #else
        static let radius = 20.0
    #endif
}

/// Rows that belong together, with what they are above them.
struct DetailsGroup<Rows: View>: View {
    var title: String?
    var count: Int?
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                HStack {
                    Text(title)
                    Spacer(minLength: 8)
                    if let count { Text(count, format: .number).monospacedDigit() }
                }
                .font(.subheadline.bold())
                .foregroundStyle(Shade.softWords)
                .padding(.horizontal, 14)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: rows) { rows in
                    ForEach(rows) { row in
                        // On the row, for the line at its edge to go on from the one above.
                        row.overlay(alignment: .top) {
                            if row.id != rows.first?.id {
                                Rectangle().fill(Shade.hairline).frame(height: 0.5).padding(.leading, 48)
                            }
                        }
                    }
                }
            }
            .background(Shade.paper, in: Self.shape)
            .clipShape(Self.shape)
        }
    }

    private static var shape: RoundedRectangle { .init(cornerRadius: DetailsShape.radius, style: .continuous) }
}

/// A sign, a line or two of words, and what stands at the end.
struct DetailsRow<Trailing: View>: View {
    var symbol = ""
    var tint = Shade.softWords
    /// The thread it stands for, with its picture in the place of the symbol.
    var thread: ThreadSummary?
    /// What of that thread it is, at the picture's corner. Without it that's how the thread stands.
    var sign: TileSign?
    /// Those of the thread the row stands for, whether it has the picture or not.
    var edge: SkyColours?
    /// A site's own, in the place of the symbol.
    var icon: UIImage?
    /// Whether there's something new in it.
    var isNew = false
    let title: String
    var detail: String?
    /// How the checks of a pull request went, after the detail.
    var checks: ChecksBadge?
    /// All of it for VoiceOver, where the words leave something to the sign.
    var spoken: String?
    /// What tapping it does; nil if it only says something.
    var action: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            if let action {
                Button(action: action) { words }
                    .buttonStyle(.plain)
                    .lightsUp(in: .rect(cornerRadius: 16))
            } else {
                words
            }
            trailing.padding(.trailing, 10)
        }
        .threadEdge(edge, width: ThreadEdge.inRows)
    }

    private var bareSign: some View { Image(sign: symbol).signed(in: tint) }

    private var words: some View {
        HStack(spacing: 12) {
            Group {
                if let icon {
                    SiteIcon(image: icon).frame(width: 22)
                } else if let thread {
                    Group {
                        if let sign {
                            ThreadTile(id: thread.id, name: thread.title, side: 30, sign: sign)
                        } else {
                            StandingTile(thread: thread)
                        }
                    }
                    .padding(.horizontal, -4)
                } else {
                    bareSign.frame(width: 22)
                }
            }
            .accessibilityHidden(true)
            if isNew { NewsDot().accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 1) {
                #if targetEnvironment(macCatalyst)
                    // A word is sooner cut short than broken.
                    Text(title).lineLimit(title.contains(" ") ? 2 : 1)
                        .layoutPriority(1)
                #else
                    Text(title).lineLimit(2)
                #endif
                if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(detail).foregroundStyle(Shade.softWords).lineLimit(2)
                        checks?.layoutPriority(1)
                    }
                    .font(.subheadline)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 6)
        }
        .padding(.leading, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken ?? "", isEnabled: spoken != nil)
    }

    #if os(visionOS)
        private static var height: Double { 60 }
    #else
        private static var height: Double { Reach.hand + 4 }
    #endif
}

/// Most are made for a light page, and some are all black.
private struct SiteIcon: View {
    @Environment(\.colorScheme) private var scheme
    let image: UIImage

    var body: some View {
        let isDark = scheme == .dark
        Image(uiImage: image).resizable().scaledToFit()
            .clipShape(.rect(cornerRadius: 3))
            .padding(isDark ? 2 : 0)
            .frame(width: 20, height: 20)
            .background(isDark ? .white : .clear, in: .rect(cornerRadius: 5))
    }
}

extension ButtonStyle where Self == AttentionButtonStyle {
    /// At the end of a `DetailsRow`.
    static var onDetailsRow: Self {
        .init(tone: .plain, height: Reach.capsule, reach: Reach.hand)
    }
}

extension DetailsRow where Trailing == DetailsChevron {
    /// One that leads somewhere.
    init(
        symbol: String = "", tint: Shade = .softWords, thread: ThreadSummary? = nil,
        sign: TileSign? = nil, edge: SkyColours? = nil, isNew: Bool = false, title: String, detail: String? = nil,
        spoken: String? = nil, action: @escaping () -> Void
    ) {
        self.init(
            symbol: symbol, tint: tint, thread: thread, sign: sign, edge: edge, isNew: isNew, title: title,
            detail: detail, spoken: spoken, action: action
        ) {
            DetailsChevron()
        }
    }
}

struct DetailsChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.bold())
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

/// The rest of a long list.
struct DetailsMore: View {
    let count: Int
    @Binding var isOpen: Bool

    var body: some View {
        Button { withAnimation(.unlessStill()) { isOpen.toggle() } } label: {
            Text(isOpen ? "Fewer" : "\(count) more")
                .foregroundStyle(Shade.link)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: Reach.hand + 4, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .lightsUp(in: .rect(cornerRadius: 16))
    }
}
