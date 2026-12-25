import SwiftUI

/// What the page and its plugins have to say about a thread in a word or two,
/// in a line above the message box. What goes on in it is said in the thread.
struct WorkBar: View {
    let shell: WebShell

    var body: some View {
        let chips = shell.notices.state.chips
        if !chips.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(chips) { ChipButton(notices: shell.notices, chip: $0) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }
}

/// A small button in the line above the message box.
struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(maxWidth: 280)
            .frame(height: ButtonSize.side)
            .contentShape(.capsule)
            .fixedSize()
            .floats(in: .capsule, isButton: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Lies behind the page, as `ThreadDecisionPlace` does, and tells how full the
/// agent's context is where the line under the message box says so.
struct WorkPlace: View {
    @Bindable var shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            Color.clear.popover(
                isPresented: $shell.showsContext,
                attachmentAnchor: .rect(
                    .rect(shell.composer.contextFrame.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) {
                if let conversation = shell.conversation.current {
                    ContextPanel().environment(conversation)
                }
            }
        }
    }
}

/// What a popover or sheet from around the message box looks like.
struct Panel<Content: View>: View {
    let title: String
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        PanelFrame(title: title, height: height) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The same for something that scrolls by itself.
struct PanelFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    /// How high the popover is.
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        #if os(visionOS)
            .frame(width: 480, height: height + 140)
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 380, idealHeight: height)
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        #endif
    }
}

/// Hands its content a way to tell where in the window it is, for a menu or
/// popover of the page's to open from it.
struct AnchoredView<Content: View>: View {
    @State private var frame = CGRect.zero
    @ViewBuilder let content: (@escaping () -> CGRect) -> Content

    var body: some View {
        content { frame }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}
