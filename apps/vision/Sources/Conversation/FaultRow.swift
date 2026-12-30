import SwiftUI

extension Fault.Sort {
    var symbol: String {
        switch self {
        case .limit: "hourglass"
        case .access: "person.badge.key"
        case .network: "wifi.exclamationmark"
        case .provider: "exclamationmark.icloud"
        case .refused: "nosign"
        case .length: "text.append"
        case .other: "exclamationmark.triangle.fill"
        }
    }

    /// Some pass by themselves. The others need someone.
    var shade: Shade {
        switch self {
        case .limit, .network, .provider: .warning
        case .access, .refused, .length, .other: .alarming
        }
    }
}

/// What kept the agent from going on, in a few words. All it said is one touch away.
struct FaultRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.sendingShell) private var shell
    let fault: Fault
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                conversation.willUnfold()
                isOpen.toggle()
            } label: {
                head
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("fault")
            if isOpen {
                Text(fault.text)
                    .font(.footnote)
                    .foregroundStyle(Shade.softWords)
                    .textSelection(.enabled)
                    .padding(.leading, 32)
                    .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, GalleryCard.margin)
        .background(Shade.paper, in: GalleryCard.shape)
        .contentShape(.contextMenuPreview, GalleryCard.shape)
        .contextMenu {
            if let command = fault.command {
                Button("Copy command", systemImage: "terminal") { UIPasteboard.general.string = command }
            }
            Button("Copy", systemImage: "document.on.document") { UIPasteboard.general.string = fault.text }
            PassingItems(parcel: Parcel("\(fault.title)\n\n\(fault.text)", in: conversation), shell: shell)
        }
        .comesIntoView(isOpen)
        .holdsRow(isOpen)
    }

    private var head: some View {
        HStack(spacing: 10) {
            Image(systemName: fault.sort.symbol)
                .foregroundStyle(fault.sort.shade)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(fault.title).bold()
                    if fault.count > 1 {
                        Text("\(fault.count) times").foregroundStyle(Shade.softWords)
                    }
                }
                if let command = fault.command {
                    Text("Run \(Text(command).font(.code(.footnote)))")
                        .font(.footnote).foregroundStyle(Shade.softWords)
                } else if let note = fault.note {
                    Text(note).font(.footnote).foregroundStyle(Shade.softWords).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .multilineTextAlignment(.leading)
        .padding(.vertical, 10)
        .frame(minHeight: Reach.hand)
        .contentShape(.rect)
    }
}
