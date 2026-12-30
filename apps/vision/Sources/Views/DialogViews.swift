import SwiftUI

/// Shows the page's dialogs the system's way: a question, or one for a single
/// name, in an alert and anything longer in a sheet.
struct DialogPresenter: ViewModifier {
    let dialogs: PageDialogs
    @State private var text = ""
    /// Stays for as long as the alert takes to leave.
    @State private var asked: PageDialog?

    func body(content: Content) -> some View {
        content
            .onChange(of: dialogs.alert) { old, new in
                guard let new else { return }
                asked = new
                if new.id != old?.id { text = new.field?.value ?? "" }
            }
            .alert(
                asked?.title ?? "",
                // Every way out of it is a button of its own.
                isPresented: Binding(get: { dialogs.alert != nil }, set: { _ in }),
                presenting: asked
            ) { dialog in
                if let field = dialog.field { DialogTextField(item: field, text: $text) }
                ForEach(dialog.actions.filter { $0.id != dialog.cancel?.id }) { action in
                    Button(
                        dialog.label(of: action),
                        role: action.isDestructive == true ? .destructive : nil
                    ) { answer(action, dialog) }
                    .keyboardShortcut(action.id == dialog.main?.id ? .defaultAction : nil)
                    .disabled(action.isDisabled == true)
                }
                Button(
                    dialog.cancel?.title ?? (dialog.actions.isEmpty ? "OK" : "Cancel"),
                    role: .cancel
                ) { dialogs.dismiss(dialog) }
            } message: { dialog in
                if !dialog.words.isEmpty { Text(dialog.words) }
            }
            .presentsSheet(
                item: Binding(
                    get: { dialogs.sheet },
                    set: { if $0 == nil, let open = dialogs.sheet { dialogs.dismiss(open) } })
            ) { DialogSheet(dialogs: dialogs, dialog: $0) }
    }

    private func answer(_ action: PageDialog.Item, _ dialog: PageDialog) {
        dialogs.answer(action, writing: text, in: dialog.field)
    }
}

private struct DialogTextField: View {
    let item: PageDialog.Item
    @Binding var text: String

    var body: some View {
        Group {
            if item.input == "password" {
                SecureField(prompt, text: $text)
            } else if item.input == "multiline" {
                TextField(prompt, text: $text, axis: .vertical).lineLimit(3...12)
            } else {
                TextField(prompt, text: $text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(isPlain ? .sentences : .never)
                    .autocorrectionDisabled()
            }
        }
        .accessibilityLabel(item.title)
        .disabled(item.isDisabled == true)
    }

    private var prompt: String { item.placeholder ?? item.title }

    /// Paths, addresses and the like are to stay as they're typed.
    private var isPlain: Bool {
        item.input == "text" && item.placeholder?.contains("/") != true
            && !item.title.localizedCaseInsensitiveContains("path")
    }

    private var keyboard: UIKeyboardType {
        switch item.input {
        case "email": .emailAddress
        case "url": .URL
        case "number": .numbersAndPunctuation
        default: .default
        }
    }
}

private struct DialogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let dialogs: PageDialogs
    let dialog: PageDialog

    var body: some View {
        NavigationStack {
            Form {
                if let message = dialog.message {
                    Section { note(message) }
                }
                ForEach(groups, id: \.first?.id) { group in
                    Section { ForEach(group) { row($0) } }
                }
                if !others.isEmpty {
                    Section { ForEach(others) { button($0) } }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if !results.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(results) { words($0.title, isError: $0.isError == true) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle(dialog.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if let main = dialog.main {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(dialog.label(of: main)) { dialogs.press(main) }
                            .disabled(main.isDisabled == true)
                    }
                }
            }
        }
        #if os(visionOS)
            .frame(width: 560, height: isLong ? 640 : 460)
        #else
            .presentationDetents(isLong ? [.large] : [.medium, .large])
        #endif
    }

    /// What isn't what the dialog is for, nor a way out.
    private var others: [PageDialog.Item] {
        dialog.actions.filter { $0.id != dialog.main?.id && $0.id != dialog.cancel?.id }
    }

    private var isLong: Bool { dialog.items.contains { $0.kind == .path || $0.kind == .row } }

    /// What comes of a choice in a long list is said below it, always in sight.
    private var results: [PageDialog.Item] {
        guard isLong else { return [] }
        return dialog.items.reversed().prefix { $0.kind == .words && $0.icon == nil }.reversed()
    }

    /// Items of a kind go together.
    private var groups: [[PageDialog.Item]] {
        dialog.items.dropLast(results.count).reduce(into: []) { groups, item in
            let isSame = groups.last?.last.map { family(of: $0) == family(of: item) }
            if isSame == true {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
    }

    private func family(of item: PageDialog.Item) -> Int {
        switch item.kind {
        case .words: item.icon == nil ? 0 : 1
        case .path, .row: 1
        case .option: 2
        case .text, .choice, .toggle, .button: 3
        }
    }

    @ViewBuilder
    private func row(_ item: PageDialog.Item) -> some View {
        switch item.kind {
        case .words:
            if let icon = item.icon {
                label(item.title, icon).foregroundStyle(Shade.softWords)
            } else {
                note(item.title, isError: item.isError == true)
            }
        case .text:
            DialogField(dialogs: dialogs, item: item)
        case .choice:
            Picker(item.title, selection: choice(item)) {
                ForEach(item.options ?? []) { Text($0.title).tag($0.value) }
            }
            .disabled(item.isDisabled == true)
        case .toggle:
            Toggle(
                item.title,
                isOn: Binding(get: { item.isOn == true }, set: { _ in dialogs.press(item) })
            )
            .disabled(item.isDisabled == true)
        case .option:
            Button {
                dialogs.press(item)
            } label: {
                HStack {
                    Text(item.title).foregroundStyle(Color.primary)
                    Spacer()
                    if item.isOn == true {
                        Image(systemName: "checkmark").bold()
                    }
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(item.isOn == true ? .isSelected : [])
            .disabled(item.isDisabled == true)
        case .row:
            Button {
                dialogs.press(item)
            } label: {
                HStack {
                    label(item.title, item.icon).foregroundStyle(Color.primary)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.bold())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .disabled(item.isDisabled == true)
        case .button:
            button(item)
        case .path:
            FolderBar(dialogs: dialogs, item: item)
        }
    }

    private func choice(_ item: PageDialog.Item) -> Binding<String> {
        Binding(get: { item.value ?? "" }, set: { dialogs.type($0, into: item) })
    }

    @ViewBuilder
    private func button(_ item: PageDialog.Item) -> some View {
        if item.opensMenu == true {
            MenuRow(dialogs: dialogs, item: item)
        } else {
            Button(item.title, role: item.isDestructive == true ? .destructive : nil) {
                dialogs.press(item)
            }
            .disabled(item.isDisabled == true)
        }
    }

    private func label(_ title: String, _ icon: String?) -> some View {
        Label {
            Text(title).lineLimit(1).truncationMode(.middle)
        } icon: {
            if let symbol = PageMenuIcon.symbol(for: icon) { Image(sign: symbol) }
        }
    }

    private func words(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(Shade.softWords))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String, isError: Bool = false) -> some View {
        words(text, isError: isError)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }
}

/// One of a dialog's fields. The page hears of every change.
private struct DialogField: View {
    let dialogs: PageDialogs
    let item: PageDialog.Item
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(dialogs: PageDialogs, item: PageDialog.Item) {
        self.dialogs = dialogs
        self.item = item
        _text = State(initialValue: item.value ?? "")
    }

    var body: some View {
        if let format = Self.formats[item.input ?? ""] {
            DatePicker(
                item.title, selection: date(format), in: range(format),
                displayedComponents: format.components
            )
            .disabled(item.isDisabled == true)
        } else {
            DialogTextField(item: item, text: $text)
                .focused($isFocused)
                .onSubmit { dialogs.enter(item) }
                .onChange(of: text) { if text != item.value { dialogs.type(text, into: item) } }
                .onChange(of: item.value) { if !isFocused { text = item.value ?? "" } }
        }
    }

    private struct Format {
        let components: DatePickerComponents
        let formatter: DateFormatter

        init(_ components: DatePickerComponents, _ pattern: String) {
            self.components = components
            formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = pattern
        }
    }

    private static let formats = [
        "date": Format(.date, "yyyy-MM-dd"),
        "time": Format(.hourAndMinute, "HH:mm"),
        "datetime-local": Format([.date, .hourAndMinute], "yyyy-MM-dd'T'HH:mm"),
    ]

    private func date(_ format: Format) -> Binding<Date> {
        Binding(
            get: { item.value.flatMap(format.formatter.date(from:)) ?? .now },
            set: { dialogs.type(format.formatter.string(from: $0), into: item) })
    }

    private func range(_ format: Format) -> ClosedRange<Date> {
        let first = item.min.flatMap(format.formatter.date(from:)) ?? .distantPast
        let last = item.max.flatMap(format.formatter.date(from:)) ?? .distantFuture
        return first...max(first, last)
    }
}

/// Where a list of folders is, with the way up.
private struct FolderBar: View {
    let dialogs: PageDialogs
    let item: PageDialog.Item
    @State private var anchor = MenuAnchor()

    /// The first one, where the machine has several drives to choose from.
    private var drive: PageDialog.Item? { item.crumbs?.first { $0.opensMenu == true } }
    private var folders: [PageDialog.Item] {
        (item.crumbs ?? []).filter { $0.opensMenu != true }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let up = item.up?.first { icon(up) }
            if let drive { button(for: drive) }
            if let last = folders.last { path(to: last) }
            Spacer(minLength: 0)
            ForEach(item.actions ?? []) { icon($0) }
        }
        .buttonStyle(.borderless)
        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
    }

    private func path(to last: PageDialog.Item) -> some View {
        Menu {
            ForEach(folders.dropLast().reversed()) { crumb in
                Button(crumb.title) { dialogs.press(crumb) }.disabled(crumb.isDisabled == true)
            }
        } label: {
            HStack(spacing: 6) {
                Text(last.title).bold().lineLimit(1)
                Image(systemName: "chevron.down.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .imageScale(.small)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .tint(.primary)
        .disabled(folders.count < 2)
        .accessibilityLabel(last.title)
        .accessibilityHint("Leads to the folders around it")
    }

    private func button(for drive: PageDialog.Item) -> some View {
        Button {
            dialogs.openMenu(drive, from: anchor.view)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "internaldrive")
                Text(drive.title).bold().lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
            .background { anchor }
        }
        .tint(.primary)
        .disabled(drive.isDisabled == true)
        .accessibilityLabel("Drive")
        .accessibilityValue(drive.title)
    }

    private func icon(_ item: PageDialog.Item) -> some View {
        Button {
            dialogs.press(item)
        } label: {
            Image(sign: PageMenuIcon.symbol(for: item.icon) ?? "ellipsis")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(item.title)
        .disabled(item.isDisabled == true)
    }
}

/// A button of a dialog's that opens one of the page's menus.
private struct MenuRow: View {
    let dialogs: PageDialogs
    let item: PageDialog.Item
    @State private var anchor = MenuAnchor()

    var body: some View {
        Button {
            dialogs.openMenu(item, from: anchor.view)
        } label: {
            HStack {
                Text(item.title).foregroundStyle(Color.primary)
                Spacer()
                if let value = item.value { Text(value).foregroundStyle(Shade.softWords) }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
                    .background { anchor }
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .disabled(item.isDisabled == true)
    }
}

/// What one of the page's menus opens from.
private struct MenuAnchor: UIViewRepresentable {
    let view = UIView()

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ view: UIView, context: Context) {}
}
