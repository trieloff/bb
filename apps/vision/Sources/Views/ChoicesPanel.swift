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
/// or that can be searched, or that has settings of its own.
private struct ChoicesPanel: View {
    @Environment(\.dismiss) private var dismiss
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
    private var tabs: [PageMenu.Item] { menu.sections.first { $0.style == .tabs }?.items ?? [] }
    private var settings: [PageMenu.Section] {
        menu.sections.filter { [.settings, .menu, .slider].contains($0.style) }
    }
    /// What else is chosen here, from buttons of their own in the page.
    private var others: [PageComposer.Control] {
        choices.isFurther ? [] : choices.companion?.controls() ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            level
                // The page has one level at a time, and so does this.
                .id(choices.isFurther ? choices.title : nil)
                .transition(.push(from: choices.isFurther ? .trailing : .leading))
        }
        .animation(.snappy, value: choices.isFurther)
        .frame(idealWidth: Self.width, maxWidth: .infinity, alignment: .top)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .presentationDetents(height > 0 ? [.height(height)] : [.medium])
        .onChange(of: query) { choices.search(query) }
    }

    private var level: some View {
        VStack(spacing: 0) {
            header
            if !tabs.isEmpty { strip }
            if let prompt = menu.search {
                field(prompt)
                // It keeps its size while the list gets shorter.
                list.frame(height: settings.isEmpty ? 340 : 260)
            } else {
                list.frame(maxHeight: 520).fixedSize(horizontal: false, vertical: true)
            }
            if !settings.isEmpty || !others.isEmpty {
                if !menu.sections.isEmpty { Divider().padding(.horizontal, 16) }
                VStack(spacing: 0) {
                    ForEach(Array(settings.enumerated()), id: \.offset) { _, section in
                        setting(section)
                    }
                    ForEach(others) { other($0) }
                }
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if let title = choices.title {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, BoxSize.target + 16)
                .frame(maxWidth: .infinity, minHeight: BoxSize.target)
                .overlay(alignment: .leading) {
                    Group {
                        if choices.isFurther {
                            corner("Back", "chevron.backward", action: choices.goBack)
                                .accessibilityIdentifier("previous-choices")
                        } else {
                            corner("Close", "xmark") { dismiss() }
                        }
                    }
                    .padding(.leading, 8)
                }
                .padding(.top, 10)
                .padding(.bottom, 2)
        }
    }

    private func corner(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .fontWeight(.semibold)
                .frame(width: BoxSize.target, height: BoxSize.target)
                .contentShape(.circle)
                .lightsUp(in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tabs, id: \.id) { tab in
                    Button {
                        query = ""
                        choices.choose(tab)
                    } label: {
                        HStack(spacing: 6) {
                            if let logo = tab.logo.flatMap({ choices.logos.images[$0] }) {
                                Image(uiImage: logo).resizable().scaledToFit()
                                    .frame(width: 18, height: 18)
                            }
                            Text(tab.title).fontWeight(tab.checked == true ? .semibold : .regular)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .frame(height: Self.rowHeight - 8)
                        .background(
                            tab.checked == true
                                ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.quaternary),
                            in: .capsule
                        )
                        .contentShape(.capsule)
                        .lightsUp(in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab.checked == true ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, 6)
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
        .padding(.vertical, 6)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let sections = menu.sections.filter { $0.style == nil }
                ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                    if index > 0, !section.items.isEmpty, section.title == nil {
                        Divider().padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    if let title = section.title, title != choices.title {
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
            .padding(.bottom, settings.isEmpty ? 12 : 6)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: - Rows

    @ViewBuilder
    private func setting(_ section: PageMenu.Section) -> some View {
        if section.style == .menu {
            LabeledContent(section.title ?? "") {
                Picker(
                    section.title ?? "",
                    selection: Binding(
                        get: { section.items.first { $0.checked == true }?.id },
                        set: { id in section.items.first { $0.id == id }.map(choices.choose) })
                ) {
                    ForEach(section.items, id: \.id) { Text($0.title).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .frame(minHeight: Self.rowHeight)
        } else if let slider = section.slider {
            StepSlider(title: section.title ?? "", slider: slider, choices: choices) {
                ForEach(section.items, id: \.id) { item in
                    Toggle(
                        item.title, systemImage: PageMenuIcon.symbol(for: item.icon) ?? "sparkles",
                        isOn: Binding(
                            get: { item.checked == true }, set: { _ in choices.choose(item) })
                    )
                    .toggleStyle(.button)
                    .buttonBorderShape(.circle)
                    .labelStyle(.iconOnly)
                    .disabled(item.disabled)
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: Self.rowHeight)
        } else {
            if let title = section.title {
                Text(title).font(.footnote).foregroundStyle(.secondary).padding(10)
            }
            ForEach(section.items, id: \.id) { item in
                if item.isSwitch {
                    Toggle(
                        isOn: Binding(
                            get: { item.checked == true }, set: { _ in choices.choose(item) })
                    ) { words(item) }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .frame(minHeight: Self.rowHeight)
                    .disabled(item.disabled)
                } else {
                    row(item)
                }
            }
        }
    }

    /// Its choices replace these here. Some only say something.
    private func other(_ control: PageComposer.Control) -> some View {
        Button {
            choices.open(control)
        } label: {
            HStack(spacing: 12) {
                if let symbol = PageMenuIcon.symbol(for: control.icon) ?? Self.symbols[control.title]
                {
                    Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
                }
                Text(control.title)
                Spacer(minLength: 0)
                if control.kind != .label {
                    if let value = control.label, value != control.title {
                        Text(value).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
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
        .disabled(control.kind == .label || control.isDisabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(control.kind == .label ? [] : .isButton)
    }

    /// For what the page gives no picture of its own.
    private static let symbols = [
        "Permission mode": "hand.raised", "Agent options": "slider.horizontal.3",
    ]

    private func words(_ item: PageMenu.Item) -> some View {
        HStack(spacing: 12) {
            if let symbol = PageMenuIcon.symbol(for: item.icon) {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .foregroundStyle(item.destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                if let subtitle = item.subtitle, !item.submenu {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ item: PageMenu.Item) -> some View {
        Button {
            choices.choose(item)
        } label: {
            HStack(spacing: 12) {
                words(item)
                Spacer(minLength: 0)
                if item.submenu {
                    if let value = item.subtitle { Text(value).foregroundStyle(.secondary) }
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                } else if item.checked == true {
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

/// Steps from less to more. The page names the step it's on, a moment after it
/// has taken it.
private struct StepSlider<Extra: View>: View {
    let title: String
    let slider: PageMenu.Section.Slider
    let choices: PageChoices
    @ViewBuilder let extra: Extra
    @State private var step: Double?

    var body: some View {
        HStack(spacing: 12) {
            Slider(
                value: Binding(get: { step ?? slider.value }, set: { move(to: $0) }),
                in: 0...max(1, slider.maximum), step: 1
            ) {
                Text(title)
            }
            .accessibilityValue(slider.text)
            .disabled(slider.isDisabled)
            extra
        }
        .onChange(of: slider.value) { step = nil }
    }

    private func move(to next: Double) {
        guard next != step ?? slider.value else { return }
        step = next
        choices.slide(slider, to: next)
    }
}
