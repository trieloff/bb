import SwiftUI

/// Lies behind the page, as `WorkPlace` does, and lets the person choose where
/// the button is that asked.
struct ChoicesPlace: View {
    let shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let button = shell.choices?.frame ?? .zero
            Color.clear.popover(
                item: Binding(
                    get: { shell.choices }, set: { if $0 == nil { shell.leaveChoices() } }),
                attachmentAnchor: .rect(.rect(button.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) { ChoicesPanel(choices: $0) }
        }
    }
}

/// One of the page's choices that says more of each than a menu has room for,
/// or that can be searched.
private struct ChoicesPanel: View {
    let choices: PageChoices
    @State private var query = ""
    @State private var height = 0.0

    #if os(visionOS)
        private static let width = 420.0
        private static let rowHeight = 60.0
    #else
        private static let width = 340.0
        private static let rowHeight = 44.0
    #endif

    private var menu: PageMenu { choices.menu }

    var body: some View {
        VStack(spacing: 0) {
            if let title = menu.title {
                Text(title)
                    .font(.headline)
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
            }
            if let prompt = menu.search {
                field(prompt)
                // It keeps its size while the list gets shorter.
                list.frame(height: 340)
            } else {
                list.frame(maxHeight: 520).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(idealWidth: Self.width, maxWidth: .infinity, alignment: .top)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .presentationDetents(height > 0 ? [.height(height)] : [.medium])
        .onChange(of: query) { choices.search(query) }
    }

    private func field(_ prompt: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(.quaternary, in: .capsule)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(menu.sections.enumerated()), id: \.offset) { index, section in
                    if index > 0, !section.items.isEmpty, section.title == nil {
                        Divider().padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    if let title = section.title, title != menu.title {
                        Text(title)
                            .font(.footnote.weight(section.items.isEmpty ? .regular : .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                    }
                    ForEach(section.items, id: \.id) { row($0) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func row(_ item: PageMenu.Item) -> some View {
        Button {
            choices.choose(item)
        } label: {
            HStack(spacing: 12) {
                if let symbol = PageMenuIcon.symbol(for: item.icon) {
                    Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .foregroundStyle(item.destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    if let subtitle = item.subtitle {
                        Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if item.checked == true {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: Self.rowHeight)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.4 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(item.checked == true ? [.isButton, .isSelected] : .isButton)
    }
}
