import SwiftUI

/// The page's short notices, at the top, where the system has its own. The page
/// takes them away again.
struct ToastLayer: View {
    let notices: PageNotices

    var body: some View {
        VStack(spacing: 8) {
            ForEach(notices.state.toasts) { toast in
                NoticeContent(notices: notices, notice: toast)
                    .frame(maxWidth: 440)
                    .hovers(in: .rect(cornerRadius: NoticeContent.radius))
                    .gesture(leave(toast))
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("toast")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.snappy(duration: 0.3), value: notices.state.toasts.map(\.id))
    }

    /// Goes the way it came.
    private func leave(_ toast: PageNotices.Notice) -> some Gesture {
        DragGesture(minimumDistance: 12).onEnded { drag in
            guard drag.predictedEndTranslation.height < -40, let dismiss = toast.dismiss else {
                return
            }
            notices.press(dismiss)
        }
    }
}

extension View {
    /// What lies over everything in the window for a moment.
    @ViewBuilder
    fileprivate func hovers(in shape: some InsettableShape) -> some View {
        #if os(visionOS)
            glassBackgroundEffect(in: shape)
        #else
            glassEffect(.regular, in: shape)
        #endif
    }
}

/// What the page has above its message box, such as that a thread is archived.
struct NoticeCard: View {
    let notices: PageNotices
    let notice: PageNotices.Notice

    var body: some View {
        Group {
            if isLine {
                line
            } else {
                NoticeContent(notices: notices, notice: notice)
                    .floats(in: .rect(cornerRadius: NoticeContent.radius))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notice")
    }

    /// One that says little, with one button at most, looks as what the app
    /// says itself in that place.
    private var isLine: Bool {
        notice.toggle == nil && notice.dismiss == nil && notice.actions.count < 2
            && notice.title.count < 40 && (notice.message ?? "").count < 60
            && notice.items?.isEmpty != false
    }

    private var line: some View {
        StripLine(
            tone: .plain, symbol: PageMenuIcon.symbol(for: notice.icon) ?? "info.circle", spoken: ""
        ) {
            Text(notice.title).fontWeight(.semibold)
            if let message = notice.message {
                Text(message).font(.subheadline).foregroundStyle(Shade.softWords)
            }
        } button: {
            if let action = notice.actions.first {
                NoticeButton(notices: notices, item: action)
                    .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
            }
        }
    }
}

/// The same for a page without a message box.
struct NoticeLayer: View {
    let shell: WebShell
    @State private var height = 0.0

    var body: some View {
        let scale = shell.webView.scrollView.zoomScale
        if shell.composer.state == nil,
            let place = shell.notices.state.frame?.scaled(by: scale), !isCovered(place)
        {
            GeometryReader { proxy in
                VStack(spacing: 8) {
                    WorkBar(shell: shell)
                    ForEach(shell.notices.state.cards) {
                        NoticeCard(notices: shell.notices, notice: $0)
                    }
                }
                .frame(width: place.width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Double.self) { $0.size.height } action: {
                    height = $0
                    shell.notices.setHeight($0 / scale)
                }
                .padding(.leading, place.minX)
                .padding(.top, max(0, place.maxY - height - ConversationLayer.inset(proxy)))
            }
        }
    }

    /// Whether the page has something over it, such as a dialog.
    private func isCovered(_ place: CGRect) -> Bool {
        shell.conversation.place?.covers.contains { $0.intersects(place) } == true
    }
}

private struct NoticeContent: View {
    static let radius = 22.0
    let notices: PageNotices
    let notice: PageNotices.Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let toggle = notice.toggle {
                    Button {
                        notices.press(toggle)
                    } label: {
                        HStack(spacing: 8) {
                            words
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(notice.isOpen == true ? 90 : 0))
                        }
                        .frame(minHeight: ButtonSize.side)
                        .contentShape(.rect)
                        .lightsUp(in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(notice.isOpen == true ? "Expanded" : "Collapsed")
                } else {
                    words.frame(minHeight: ButtonSize.side)
                }
                if isBrief { buttons }
                if let dismiss = notice.dismiss {
                    Button("Dismiss", systemImage: "xmark") { notices.press(dismiss) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(
                            RoomyButtonStyle(
                                width: ButtonSize.side, height: ButtonSize.side,
                                corner: ButtonSize.side / 2)
                        )
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            if let items = notice.items, !items.isEmpty {
                NoticeItems(notices: notices, items: items)
                    .padding(.leading, Self.indent)
            }
            if !isBrief, !notice.actions.isEmpty {
                HStack(spacing: 8) { buttons }.padding(.leading, Self.indent)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, notice.dismiss == nil ? 16 : 6)
        .padding(.vertical, 6)
        .padding(.bottom, isBrief && notice.items?.isEmpty != false ? 0 : 6)
    }

    private static let indent = 32.0

    /// Whether there's room for its buttons beside what it says.
    private var isBrief: Bool { notice.message == nil && notice.actions.count == 1 }

    private var words: some View {
        HStack(spacing: 10) {
            Group {
                if notice.icon == "Loading" || notice.icon == "Spinner" {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: PageMenuIcon.symbol(for: notice.icon) ?? "info.circle")
                        .symbolVariant(tint == nil ? .none : .fill)
                        .foregroundStyle(tint ?? .secondary)
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.subheadline.weight(.medium)).lineLimit(4)
                if let message = notice.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(8)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var tint: Color? {
        switch notice.icon {
        case "CircleCheck": .green
        case "AlertTriangle": .orange
        case "AlertCircle", "CircleX": .red
        default: nil
        }
    }

    private var buttons: some View {
        ForEach(notice.actions) { NoticeButton(notices: notices, item: $0) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .font(.subheadline)
    }
}

private struct NoticeButton: View {
    let notices: PageNotices
    let item: PageNotices.Item

    var body: some View {
        AnchoredView { frame in
            Button(role: item.isDestructive == true ? .destructive : nil) {
                notices.press(item, at: frame())
            } label: {
                if item.isIcon == true {
                    Image(systemName: PageMenuIcon.symbol(for: item.icon) ?? "ellipsis")
                } else {
                    Text(item.value ?? item.title).lineLimit(1)
                }
            }
            .accessibilityLabel(item.title)
            .disabled(item.isDisabled == true)
        }
    }
}

/// What the page tells once something is opened.
private struct NoticeItems: View {
    let notices: PageNotices
    let items: [PageNotices.Item]
    var onPress: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { item in
                    switch item.kind {
                    case .row: row(item)
                    case .button: NoticeButton(notices: notices, item: item)
                    default:
                        Text(item.title)
                            .font(.footnote)
                            .foregroundStyle(
                                item.isError == true ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)
                            )
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 240)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: PageNotices.Item) -> some View { NoticeRow(item: item) {
        onPress()
        notices.press(item.id)
    } }
}

private struct NoticeRow: View {
    let item: PageNotices.Item
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol = PageMenuIcon.symbol(for: item.icon) {
                    Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
                }
                Text(AttributedString(changes: item.value ?? item.title))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(item.isDisabled == true)
        .accessibilityLabel(item.title)
    }
}

/// Something the page has to say about the thread, in the line above the
/// message box.
struct ChipButton: View {
    let notices: PageNotices
    let chip: PageNotices.Chip

    var body: some View {
        Button {
            notices.press(chip)
        } label: {
            HStack(spacing: 6) {
                if let symbol = PageMenuIcon.symbol(for: chip.icon) {
                    Image(systemName: symbol).foregroundStyle(.secondary)
                }
                if let label = chip.label {
                    Text(AttributedString(changes: label))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .monospacedDigit()
                } else {
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(ChipStyle())
        .disabled(chip.isDisabled)
        .opacity(chip.isDisabled ? 0.5 : 1)
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            notices.frames[chip.id] = $0
        }
        .accessibilityLabel(chip.title)
        .accessibilityIdentifier("chip")
    }
}

/// Lies behind the page, as `WorkPlace` does, and tells more where the chip is.
struct ChipPlace: View {
    let notices: PageNotices
    /// Stays for as long as the popover takes to leave.
    @State private var shown: PageNotices.Chip?

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let frame = shown.flatMap { notices.frames[$0.id] } ?? .zero
            Color.clear.popover(
                isPresented: Binding(get: { notices.open != nil }, set: { if !$0 { fold() } }),
                attachmentAnchor: .rect(.rect(frame.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) {
                if let shown {
                    Panel(title: shown.label ?? shown.title, height: 320) {
                        NoticeItems(notices: notices, items: shown.items, onPress: fold)
                    }
                }
            }
        }
        .onChange(of: notices.open) { if let open = notices.open { shown = open } }
    }

    private func fold() {
        if let open = notices.open { notices.press(open.id) }
    }
}

extension AttributedString {
    /// Has lines added and removed, such as "+12 −3", in their colours.
    init(changes text: String) {
        self.init()
        for (index, word) in text.split(separator: " ").enumerated() {
            var part = AttributedString((index > 0 ? " " : "") + word)
            if word.count > 1, word.dropFirst().allSatisfy({ $0.isNumber || $0 == "," }) {
                switch word.first {
                case "+": part.foregroundColor = .green
                case "-", "−", "–": part.foregroundColor = .red
                default: break
                }
            }
            self += part
        }
    }
}
