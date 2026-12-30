import SwiftUI

/// A page an agent put in its message, live, at its own height.
struct AgentPageView: View {
    @Environment(Conversation.self) private var conversation
    @Environment(PageLook.self) private var look: PageLook?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let page: AgentPage
    @State private var content: Conversation.PageContent?
    @State private var dressed: Dressed?
    @State private var height: Double?
    @State private var isInView = false
    /// Whether it runs. One long out of sight is let go, unless something was put into it.
    @State private var isAlive = false
    @State private var isTouched = false
    @State private var isLarge = false
    @Namespace private var space

    private struct Dressed: Equatable {
        let document, theme: String
    }

    private struct Need: Equatable {
        let page: AgentPage
        let isAlive, isDark: Bool
        let look: PageLook.Look?
    }

    private static let patience = Duration.seconds(60)

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            switch content {
            case .failure(let reason):
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Shade.softWords)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .text(let text):
                paper(text).grows(page, isOpen: isLarge, in: space)
                enlarge
            case .page, nil:
                frame.grows(page, isOpen: isLarge, in: space)
                enlarge
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { isInView = $0 }
        .task(id: isInView && !conversation.waits) {
            if isInView, !conversation.waits { return isAlive = true }
            guard (try? await Task.sleep(for: Self.patience)) != nil, !isTouched else { return }
            isAlive = false
        }
        .task(id: need) { await dress() }
        .presentsSheet(isPresented: $isLarge) {
            LargePage(title: page.name, content: content, document: dressed?.document, theme: dressed?.theme)
                .grown(from: page, in: space)
        }
        .holdsRow(isAlive || isLarge)
        .holdsRow(isTouched, hasWriting: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent-page")
    }

    private var need: Need {
        .init(page: page, isAlive: isAlive, isDark: colorScheme == .dark, look: look?.current)
    }

    private func dress() async {
        guard isAlive else { return dressed = nil }
        if content == nil { content = await conversation.content(of: page) }
        await look?.refresh(conversation.pageTokens())
        guard case .page(let html, let base) = content, !Task.isCancelled else { return }
        let look = look?.current ?? .init(isDark: colorScheme == .dark)
        guard let theme = await conversation.pageTheme(look.json) else { return }
        // A page that runs only changes its colours.
        var document = dressed?.document
        if document == nil {
            document = await conversation.pageDocument(html, base: base, look.json)
        }
        if let document, !Task.isCancelled { dressed = Dressed(document: document, theme: theme) }
    }

    private var frame: some View {
        let shape = GalleryCard.shape
        return ZStack {
            if let dressed {
                AgentPageFrame(
                    document: dressed.document, theme: dressed.theme,
                    onHeight: {
                        height = $0
                        PageHeights.remember($0, of: page)
                    }, onTouch: { isTouched = true }
                )
                .transition(.opacity)
            } else {
                shape.fill(Shade.paper)
            }
        }
        .frame(height: PageHeights.height(of: page, reported: height) * PageStyle.scale(for: typeSize))
        .clipShape(shape)
        .overlay { shape.strokeBorder(.separator, lineWidth: 0.5) }
    }

    private func paper(_ text: MessageText) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(page.name, systemImage: "text.document").font(.subheadline.bold())
            Folded(most: 240) { MessageTextView(text: text) }
        }
        .padding(GalleryCard.margin)
        .background(Shade.paper, in: GalleryCard.shape)
    }

    private var enlarge: some View {
        Button { isLarge = true } label: {
            Label("Open large", systemImage: "arrow.up.left.and.arrow.down.right")
                .labelStyle(.iconOnly)
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
                .frame(minWidth: ButtonSize.side + 8, minHeight: ButtonSize.side)
                .contentShape(.rect.inset(by: -4))
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(content == nil)
        .accessibilityIdentifier("open-large")
    }
}

/// The same in all the room there is.
private struct LargePage: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let content: Conversation.PageContent?
    let document, theme: String?

    var body: some View {
        NavigationStack {
            Group {
                if case .text(let text) = content {
                    ScrollView { MessageTextView(text: text).padding(20) }
                } else if let document, let theme {
                    AgentPageFrame(document: document, theme: theme)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(visionOS)
            .frame(minWidth: 1000, minHeight: 760)
        #else
            .presentationSizing(.page)
        #endif
        .accessibilityIdentifier("large-page")
    }
}

extension EnvironmentValues {
    /// Whether an agent is still writing what this shows.
    @Entry var isBeingWritten = false
}

/// The place of a page whose end isn't there yet.
struct UnfinishedPage: View {
    @Environment(\.isBeingWritten) private var isBeingWritten
    let source: String

    var body: some View {
        if isBeingWritten {
            Label("Writing a page…", systemImage: "macwindow")
                .font(.subheadline)
                .foregroundStyle(Shade.softWords)
                .modifier(Pulsing(isOn: true))
        } else {
            CodeBlock(language: "html", code: source)
        }
    }
}
