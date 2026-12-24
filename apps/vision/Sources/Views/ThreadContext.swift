import SwiftUI

/// What there is to know about the thread, beside its messages, in the place
/// the page has for it.
struct ThreadContextLayer: View {
    let shell: WebShell

    var body: some View {
        if let state = shell.context.pinned {
            let frame = state.frame.scaled(by: shell.webView.scrollView.zoomScale)
            GeometryReader { proxy in
                ScrollView { ThreadContextList(context: shell.context, state: state).padding(8) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: frame.height)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: frame.width)
                    .clipShape(.rect(cornerRadius: 22))
                    .floatsSolidly(in: .rect(cornerRadius: 22))
                    .padding(.leading, frame.minX)
                    .padding(.top, max(0, frame.minY - ConversationLayer.inset(proxy)))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Thread context")
        }
    }
}

/// Lies behind the page, as `WorkPlace` does, and shows the same from the bar.
struct ThreadContextPlace: View {
    let shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let button = shell.context.button.offsetBy(dx: -place.minX, dy: -place.minY)
            Color.clear.popover(
                isPresented: Binding(
                    get: { shell.context.opened != nil },
                    set: { if !$0 { shell.context.close() } }),
                attachmentAnchor: .rect(.rect(button))
            ) {
                Panel(title: "Thread context", height: 320) {
                    if let state = shell.context.opened {
                        if state.sections.isEmpty {
                            Text("Changes, pull requests and related threads show up here.")
                                .foregroundStyle(.secondary)
                        } else {
                            ThreadContextList(context: shell.context, state: state)
                        }
                    }
                }
            }
        }
    }
}

private struct ThreadContextList: View {
    let context: PageContext
    let state: PageContext.State

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(state.sections) { section in
                if section.id != state.sections.first?.id { Divider().padding(.horizontal, 8) }
                VStack(alignment: .leading, spacing: 0) {
                    if let title = section.title { heading(title, of: section) }
                    ForEach(section.rows) { ThreadContextRow(context: context, row: $0) }
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String, of section: PageContext.Section) -> some View {
        HStack(spacing: 4) {
            if let toggle = section.toggleID {
                Button {
                    context.press(toggle)
                } label: {
                    HStack(spacing: 6) {
                        words(title, section.count)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(section.isCollapsed ? 0 : 90))
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: Self.height)
                    .contentShape(.rect)
                    .lightsUp(in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityValue(section.isCollapsed ? "Collapsed" : "Expanded")
            } else {
                words(title, section.count).padding(.horizontal, 10).frame(minHeight: Self.height)
                Spacer(minLength: 0)
            }
            ForEach(section.actions) { ThreadContextAction(context: context, action: $0) }
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func words(_ title: String, _ count: String?) -> some View {
        HStack(spacing: 6) {
            Text(title).fontWeight(.semibold)
            if let count { Text(count).monospacedDigit() }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    static let height = 44.0
}

private struct ThreadContextRow: View {
    let context: PageContext
    let row: PageContext.Row

    var body: some View {
        HStack(spacing: 0) {
            if let toggle = row.toggle {
                Toggle(
                    isOn: Binding(get: { toggle.isOn }, set: { _ in context.press(toggle.id) })
                ) { words }
                .disabled(toggle.isDisabled)
                .padding(.horizontal, 10)
                .frame(minHeight: ThreadContextList.height)
            } else if row.isPressable {
                Button {
                    context.press(row.id)
                } label: {
                    words
                        .padding(.horizontal, 10)
                        .frame(minHeight: ThreadContextList.height)
                        .contentShape(.rect)
                        .lightsUp(in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(row.isDisabled)
                .opacity(row.isDisabled ? 0.5 : 1)
            } else {
                words.padding(.horizontal, 10).frame(minHeight: ThreadContextList.height)
            }
            ForEach(row.actions) { ThreadContextAction(context: context, action: $0) }
        }
    }

    private var words: some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            }
            Text(row.title)
                .lineLimit(1)
                .foregroundStyle(row.isExpanded == nil ? .primary : .secondary)
            Spacer(minLength: 0)
            if let detail = row.detail {
                Text(Self.coloured(detail))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String? {
        if let isExpanded = row.isExpanded { return isExpanded ? "chevron.up" : "chevron.down" }
        // The page has pictures of its own for some, such as a thread's state.
        return row.icon.map { PageMenuIcon.symbol(for: $0) ?? "smallcircle.filled.circle" }
    }

    /// Lines added and removed, in the colours of the page's.
    static func coloured(_ detail: String) -> AttributedString {
        var text = AttributedString()
        for (index, word) in detail.split(separator: " ").enumerated() {
            var part = AttributedString((index > 0 ? " " : "") + word)
            if word.count > 1, word.dropFirst().allSatisfy({ $0.isNumber || $0 == "," }) {
                switch word.first {
                case "+": part.foregroundColor = .green
                case "-", "−", "–": part.foregroundColor = .red
                default: break
                }
            }
            text += part
        }
        return text
    }
}

private struct ThreadContextAction: View {
    let context: PageContext
    let action: PageContext.Action

    var body: some View {
        AnchoredView { frame in
            Button {
                context.press(action, at: frame())
            } label: {
                Group {
                    if action.hasLabel {
                        Text(action.title).font(.footnote).padding(.horizontal, 10)
                    } else {
                        Image(systemName: PageMenuIcon.symbol(for: action.icon) ?? "ellipsis")
                    }
                }
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .lightsUp(in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(action.isDisabled)
            .accessibilityLabel(action.title)
        }
    }
}
