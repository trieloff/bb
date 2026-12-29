import SwiftUI

/// Where one types in the palette. It has the keyboard from the moment it's there, and
/// takes the keys for moving in the list before they move the cursor.
struct PaletteField: UIViewRepresentable {
    enum Key { case up, down, open, openInWindow, close }

    let palette: Palette
    let onPress: (Key) -> Void

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.delegate = field
        field.placeholder = "Thread, project or command"
        field.font = .preferredFont(forTextStyle: .title3)
        field.adjustsFontForContentSizeCategory = true
        field.returnKeyType = .go
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        // The palette says it itself, beside its other signs.
        field.borderStyle = .none
        #if targetEnvironment(macCatalyst)
            field.focusEffect = nil
        #endif
        field.accessibilityIdentifier = "palette-field"
        field.setContentHuggingPriority(.defaultHigh, for: .vertical)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        field.onType = { [palette] in palette.type($0) }
        field.onPress = onPress
    }

    final class Field: UITextField, UITextFieldDelegate {
        var onType: (String) -> Void = { _ in }
        var onPress: (Key) -> Void = { _ in }

        override init(frame: CGRect) {
            super.init(frame: frame)
            addTarget(self, action: #selector(typed), for: .editingChanged)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        @objc private func typed() {
            // Half-written characters are none yet.
            if markedTextRange == nil { onType(text ?? "") }
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            onPress(.open)
            return false
        }

        // MARK: - Keys

        #if !targetEnvironment(macCatalyst)
            /// What opened the palette closes it. As a command the key would be repeated. On a Mac
            /// the menus have such keys first.
            override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
                if presses.contains(where: { $0.key.map(Self.closes) == true }) { return onPress(.close) }
                super.pressesBegan(presses, with: event)
            }

            private static func closes(_ key: UIKey) -> Bool {
                let modifiers = key.modifierFlags.intersection([.command, .control, .alternate, .shift])
                return switch key.charactersIgnoringModifiers.lowercased() {
                case "k": modifiers == .command
                case "p": modifiers == [.command, .shift]
                default: false
                }
            }
        #endif

        private static let keys: [(String, UIKeyModifierFlags, Selector)] = [
            (UIKeyCommand.inputUpArrow, [], #selector(goUp)),
            (UIKeyCommand.inputDownArrow, [], #selector(goDown)),
            ("p", .control, #selector(goUp)),
            ("n", .control, #selector(goDown)),
            ("\t", .shift, #selector(goUp)),
            ("\t", [], #selector(goDown)),
            ("\r", .command, #selector(openInWindow)),
            (UIKeyCommand.inputEscape, [], #selector(close)),
        ]

        private static let commands = keys.map { input, modifiers, action in
            let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }

        /// With half-written characters, the keys choose among those.
        override var keyCommands: [UIKeyCommand]? {
            (super.keyCommands ?? []) + (markedTextRange == nil ? Self.commands : [])
        }

        @objc private func goUp() { onPress(.up) }
        @objc private func goDown() { onPress(.down) }
        @objc private func openInWindow() { onPress(.openInWindow) }
        @objc private func close() { onPress(.close) }
    }
}

/// Who had the keyboard before the palette, and where the cursor was.
@MainActor
struct Writer {
    private weak var responder: UIResponder?
    private let range: UITextRange?

    /// Whether it was a message's box, which another thread has, too.
    var isMessage: Bool { responder is ComposerTextView }

    /// Takes the keyboard away from whoever has it, so that what's typed next can't go
    /// there any more.
    static func interrupt(in window: UIWindow?) -> Writer? {
        guard let responder = window?.firstResponder else { return nil }
        let writer = Writer(responder: responder, range: (responder as? UITextInput)?.selectedTextRange)
        responder.resignFirstResponder()
        return writer
    }

    func goOn() {
        guard let responder else { return }
        if let page = (responder as? UIView)?.page {
            _ = page.takeKeyboard()
        } else {
            responder.becomeFirstResponder()
        }
        guard let range, let input = responder as? UITextInput else { return }
        input.selectedTextRange = range
    }
}

extension UIView {
    /// Whoever of the views in it has the keyboard. The app itself only knows it for the
    /// window in front.
    fileprivate var firstResponder: UIView? {
        if isFirstResponder { return self }
        // `first` of a lazy search asks the view it finds twice, and that at every depth: in a
        // message's box this took seconds.
        for view in subviews { if let found = view.firstResponder { return found } }
        return nil
    }

    /// The page this is the inside of.
    fileprivate var page: PageWebView? {
        sequence(first: self) { $0.superview }.lazy.compactMap { $0 as? PageWebView }.first
    }
}
