import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Where the message is written: a text view of the system's, so the keyboard,
/// dictation, Scribble and the editing menu work as anywhere else.
struct ComposerText: UIViewRepresentable {
    let composer: Composer
    let shown: Composer.Shown
    let focusRequest: Composer.FocusRequest
    let insertion: Composer.Insertion
    let placeholder: String
    let spoken: String
    /// It scrolls beyond that, or once it has more than a few lines.
    let maximumHeight: Double
    private static let maximumLines = 6.0

    func makeCoordinator() -> Coordinator { Coordinator(composer: composer) }

    func makeUIView(context: Context) -> ComposerTextView {
        let view = ComposerTextView()
        view.delegate = context.coordinator
        view.composer = composer
        // Another box may have been written in since this was last told to show something.
        context.coordinator.show(composer.written, in: view)
        return view
    }

    func updateUIView(_ view: ComposerTextView, context: Context) {
        view.placeholder = placeholder
        view.accessibilityLabel = spoken
        view.take(
            UIColor(Shade.inWords.resolve(in: context.environment)),
            caret: context.environment.accents == nil ? nil : UIColor(Shade.link.resolve(in: context.environment)),
            fades: context.transaction.animation != nil)
        context.coordinator.show(shown, in: view)
        context.coordinator.follow(focusRequest, in: view)
        context.coordinator.follow(insertion, in: view)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView view: ComposerTextView, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let fitting = view.sizeThatFits(CGSize(width: width, height: .infinity)).height
        let minimum = (view.lineHeight + view.verticalInsets).rounded(.up)
        let lines = view.lineHeight * Self.maximumLines + view.verticalInsets
        let maximum = max(min(maximumHeight, lines).rounded(.up), minimum)
        view.isScrollEnabled = fitting > maximum
        return CGSize(width: width, height: min(max(fitting.rounded(.up), minimum), maximum))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        private let composer: Composer
        private var version = -1
        private var focusCount = 0
        private var insertionCount = 0
        private var isShowing = false
        #if targetEnvironment(macCatalyst)
            private let keeper: WordKeeper
        #endif

        init(composer: Composer) {
            self.composer = composer
            #if targetEnvironment(macCatalyst)
                keeper = WordKeeper { composer.knownWords() }
            #endif
            focusCount = composer.focusRequest.count
            insertionCount = composer.insertion.count
        }

        /// Shows what the box was told to, which isn't what was typed here.
        func show(_ draft: Composer.Shown, in view: ComposerTextView) {
            guard draft.version != version else { return }
            version = draft.version
            isShowing = true
            defer { isShowing = false }
            view.show(draft.parts, from: draft.from, to: draft.to)
            #if targetEnvironment(macCatalyst)
                keeper.begin(with: view)
            #endif
        }

        func follow(_ request: Composer.FocusRequest, in view: ComposerTextView) {
            guard request.count != focusCount else { return }
            focusCount = request.count
            // Not in the middle of an update, which it leads to another of.
            Task {
                if request.isFocused {
                    view.becomeFirstResponder()
                } else if composer.isLeaving {
                    view.resignFirstResponder()
                }
            }
        }

        /// Writes as the person would, so that what goes there is suggested.
        func follow(_ insertion: Composer.Insertion, in view: ComposerTextView) {
            guard insertion.count != insertionCount else { return }
            insertionCount = insertion.count
            Task {
                if !view.isFirstResponder { view.becomeFirstResponder() }
                // Beginning to write moves the cursor to the end first.
                await Task.yield()
                let isApart = view.isAfterSpace
                view.insertText(isApart ? insertion.text : " " + insertion.text)
            }
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            composer.began()
            let range = view.selectedRange
            composer.select(from: range.location, to: range.upperBound)
        }

        func textViewDidEndEditing(_ view: UITextView) { composer.ended() }

        #if targetEnvironment(macCatalyst)
            /// The keyboard asks here before it corrects a word.
            func textView(
                _ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
            ) -> Bool {
                keeper.allows(text, in: range, of: view)
            }

            /// The system's own menu, which may have other spellings.
            func textView(
                _ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
            ) -> UIMenu? {
                keeper.opensMenu()
                return nil
            }
        #endif

        func textViewDidChange(_ view: UITextView) {
            guard !isShowing, let view = view as? ComposerTextView else { return }
            #if targetEnvironment(macCatalyst)
                keeper.changed(view)
            #endif
            view.updatePlaceholder()
            composer.keys.press()
            // Half-written characters are none yet.
            guard view.markedTextRange == nil else { return }
            view.paintIssues()
            let range = view.selectedRange
            composer.edit(view.parts, from: range.location, to: range.upperBound)
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            #if targetEnvironment(macCatalyst)
                keeper.selected(in: view)
            #endif
            guard !isShowing, view.isFirstResponder, view.markedTextRange == nil else { return }
            let range = view.selectedRange
            // Typing moves the cursor before the text counts as changed.
            Task {
                guard view.selectedRange == range else { return }
                composer.select(from: range.location, to: range.upperBound)
            }
        }
    }
}

final class ComposerTextView: UITextView {
    var composer: Composer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, composer?.isExpected == true { becomeFirstResponder() }
    }

    var placeholder = "" { didSet { if placeholder != oldValue { updatePlaceholder() } } }
    private let hint = UILabel()
    /// What a mention is written in, as a link is in a message.
    private var linkColour = UIColor.tintColor
    private var hasIssues = false

    var lineHeight: Double { (font ?? .preferredFont(forTextStyle: .body)).lineHeight }
    var verticalInsets: Double { textContainerInset.top + textContainerInset.bottom }

    init() {
        super.init(frame: .zero, textContainer: nil)
        font = .preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        backgroundColor = .clear
        textColor = .label
        textContainerInset = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        textContainer.lineFragmentPadding = 0
        isScrollEnabled = false
        // They'd change what a command says.
        smartDashesType = .no
        smartQuotesType = .no
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hint.font = font
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = .placeholderText
        hint.isAccessibilityElement = false
        accessibilityIdentifier = "message-box"
        addSubview(hint)
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
        ]) { (view: ComposerTextView, _) in view.redrawMentions() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // With little room the title above says the rest.
        let width = placeholder.size(withAttributes: [.font: hint.font as Any]).width
        let words = width > bounds.width ? placeholder.prefix { $0 != " " } : placeholder[...]
        if hint.text != String(words) { hint.text = String(words) }
        hint.frame = CGRect(
            x: 0, y: textContainerInset.top, width: bounds.width, height: lineHeight)
    }

    func updatePlaceholder() {
        setNeedsLayout()
        hint.isHidden = textStorage.length > 0
    }

    // MARK: - Parts

    private var plain: [NSAttributedString.Key: Any] {
        [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label]
    }

    var parts: [MessageDraft.Part] {
        var parts: [MessageDraft.Part] = []
        let text = textStorage.string as NSString
        textStorage.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: textStorage.length)
        ) { value, range, _ in
            if let mention = value as? MentionAttachment {
                parts.append(
                    .mention(text: mention.text, resource: mention.resource, label: mention.label))
            } else {
                parts.append(.text(text.substring(with: range)))
            }
        }
        return parts
    }

    func show(_ parts: [MessageDraft.Part], from: Int, to: Int) {
        let text = NSMutableAttributedString()
        for part in parts {
            switch part {
            case .text(let string):
                text.append(NSAttributedString(string: string, attributes: plain))
            case .mention(let words, let resource, let label):
                text.append(
                    NSAttributedString(
                        attachment: MentionAttachment(text: words, resource: resource, label: label),
                        attributes: plain))
            }
        }
        attributedText = text
        typingAttributes = plain
        redrawMentions()
        let start = min(max(from, 0), text.length)
        selectedRange = NSRange(location: start, length: min(max(to, start), text.length) - start)
        updatePlaceholder()
        invalidateIntrinsicContentSize()
        // Once the box has the height it takes for the text.
        Task { scrollRangeToVisible(selectedRange) }
    }

    private func redrawMentions() {
        let all = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(.attachment, in: all) { value, range, _ in
            guard let mention = value as? MentionAttachment else { return }
            mention.dress(in: linkColour, traitCollection)
            textStorage.edited(.editedAttributes, range: range, changeInLength: 0)
        }
        paintIssues()
    }

    /// Where a new thread begins, the issues it names look like mentions.
    func paintIssues() {
        guard composer?.wall != nil else { return }
        let text = textStorage.string
        let ranges = IssueName.ranges(in: text).map { NSRange($0, in: text) }
        guard hasIssues || !ranges.isEmpty else { return }
        hasIssues = !ranges.isEmpty
        let body = UIFont.preferredFont(forTextStyle: .body)
        textStorage.beginEditing()
        textStorage.addAttributes(plain, range: NSRange(location: 0, length: textStorage.length))
        for range in ranges {
            textStorage.addAttributes(
                [.foregroundColor: linkColour, .font: UIFont.boldSystemFont(ofSize: body.pointSize)],
                range: range)
        }
        textStorage.endEditing()
        typingAttributes = plain
    }

    /// The colours of the thread it writes to. `caret` is nil for the app's own.
    func take(_ link: UIColor, caret: UIColor?, fades: Bool) {
        guard link != linkColour else { return }
        linkColour = link
        fade(fades) {
            self.tintColor = caret
            self.redrawMentions()
        }
    }

    // MARK: - Pasting

    private var pastesFiles: Bool {
        let board = UIPasteboard.general
        return !board.hasStrings
            && (board.hasImages || board.contains(pasteboardTypes: [UTType.movie.identifier]))
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), pastesFiles { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard pastesFiles, let composer else { return super.paste(sender) }
        composer.attach(UIPasteboard.general.itemProviders)
    }

    /// Mentions are copied by their names.
    override func copy(_ sender: Any?) {
        let selected = textStorage.attributedSubstring(from: selectedRange)
        guard selected.containsAttachments(in: NSRange(location: 0, length: selected.length)) else {
            return super.copy(sender)
        }
        var text = ""
        let string = selected.string as NSString
        selected.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: selected.length)
        ) { value, range, _ in
            text += (value as? MentionAttachment)?.label ?? string.substring(with: range)
        }
        UIPasteboard.general.string = text
    }

    override func cut(_ sender: Any?) {
        copy(sender)
        if let selectedTextRange { replace(selectedTextRange, withText: "") }
    }

    // MARK: - Keys

    /// With real keys Return sends, the arrows go through suggestions and earlier
    /// messages, and shortcuts that aren't about text are bb's.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let kept = presses.filter { press in
            guard let key = press.key else { return true }
            return !take(
                key.keyCode, modifiers: key.modifierFlags,
                character: key.charactersIgnoringModifiers)
        }
        if !kept.isEmpty { super.pressesBegan(kept, with: event) }
    }

    #if targetEnvironment(macCatalyst)
        /// The Mac writes a line's end by itself before a press gets here, so Return is taken
        /// as a command: alone it sends, and with any other key it begins a new line.
        private static let returns: [UIKeyCommand] =
            ([[], .shift, .alternate, .control, .command] as [UIKeyModifierFlags]).map { modifiers in
                let command = UIKeyCommand(
                    input: "\r", modifierFlags: modifiers,
                    action: modifiers.isEmpty ? #selector(sendMessage) : #selector(beginLine))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }

        /// Half-written characters are finished with Return first.
        override var keyCommands: [UIKeyCommand]? {
            (super.keyCommands ?? []) + (markedTextRange == nil ? Self.returns : [])
        }

        @objc private func sendMessage() {
            _ = take(.keyboardReturnOrEnter, modifiers: [], character: "\r")
        }

        @objc private func beginLine() { insertText("\n") }
    #endif

    private static let editing = Set("abcefiuvxz")

    /// Whether the app itself has something for it: the palette or the search, a new thread or
    /// project, and the list. Its menus only get what nobody took on the way to them.
    private static func isOurs(_ letter: Character, _ modifiers: UIKeyModifierFlags) -> Bool {
        switch letter {
        case "k", "n": true
        case "p": modifiers.contains(.shift)
        case "s": modifiers.contains(.control)
        default: false
        }
    }

    /// Whether the key wasn't for writing.
    func take(
        _ code: UIKeyboardHIDUsage, modifiers: UIKeyModifierFlags, character: String
    ) -> Bool {
        guard let composer, markedTextRange == nil else { return false }
        let modifiers = modifiers.intersection([.command, .control, .alternate, .shift])
        let hasList = composer.suggestions?.items.isEmpty == false
        switch code {
        case .keyboardReturnOrEnter where modifiers.isEmpty:
            // With nothing written the button stops the agent, which no key should
            // do by accident.
            if !composer.press(.enter), composer.hasMessage { composer.submit() }
        #if !targetEnvironment(macCatalyst)
            case .keyboardReturnOrEnter where modifiers == .command: composer.steer()
        #endif
        case .keyboardTab where modifiers.isEmpty && hasList: return composer.press(.tab)
        case .keyboardEscape: return composer.press(.escape)
        case .keyboardUpArrow where modifiers.isEmpty && (hasList || isAtStart || composer.past != nil):
            return composer.press(.up)
        case .keyboardDownArrow where modifiers.isEmpty && (hasList || composer.past != nil):
            return composer.press(.down)
        default:
            guard modifiers.contains(.command),
                let character = character.lowercased().first,
                character.isLetter, !Self.editing.contains(character),
                !Self.isOurs(character, modifiers)
            else { return false }
            composer.shortcut(
                String(character),
                [
                    "metaKey": true, "shiftKey": modifiers.contains(.shift),
                    "altKey": modifiers.contains(.alternate),
                    "ctrlKey": modifiers.contains(.control),
                ])
        }
        return true
    }

    /// Whether a new word may begin at the cursor.
    var isAfterSpace: Bool {
        let start = selectedRange.location
        guard start > 0 else { return true }
        let before = (textStorage.string as NSString).substring(
            with: NSRange(location: start - 1, length: 1))
        return before.allSatisfy(\.isWhitespace)
    }

    private var isAtStart: Bool { selectedRange == NSRange(location: 0, length: 0) }
}

/// Something in the text that isn't text, such as the mention of a file. It's one thing to
/// delete, select and go over, and looks like a link among the words around it.
final class MentionAttachment: NSTextAttachment {
    /// What stands for it in the message, and what it is as bb's JSON.
    let text, resource: String
    let label: String
    private var words = NSAttributedString()
    private var font = UIFont.preferredFont(forTextStyle: .body)

    @MainActor
    init(text: String, resource: String, label: String) {
        self.text = text
        self.resource = resource
        self.label = label
        super.init(data: nil, ofType: nil)
        accessibilityLabel = label
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @MainActor
    func dress(in colour: UIColor, _ traits: UITraitCollection) {
        let plain = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits)
        font = plain.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: 0) } ?? plain
        let cut = NSMutableParagraphStyle()
        cut.lineBreakMode = .byTruncatingTail
        words = NSAttributedString(
            string: label.replacing("\n", with: " "),
            attributes: [
                .font: font, .foregroundColor: colour.resolvedColor(with: traits),
                .paragraphStyle: cut,
            ])
        // Without one, a sign for a missing file would stand there.
        image = drawn(in: size)
    }

    private var size: CGSize {
        CGSize(width: words.size().width.rounded(.up), height: font.ascender - font.descender)
    }

    private func drawn(in size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            words.draw(
                with: CGRect(origin: .zero, size: CGSize(width: size.width, height: font.lineHeight + 1)),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
    }

    /// How wide it is with `left` free in its line, which has room for `line` in all. One that
    /// doesn't fit goes to the next line, and only what no line has room for is cut short.
    nonisolated static func width(_ width: Double, left: Double, line: Double) -> Double {
        width <= line ? width : left >= line * 0.4 ? left : line
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
        textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
    ) -> CGRect {
        let line = (textContainer?.size.width).map { min($0, proposedLineFragment.width) }
            ?? proposedLineFragment.width
        let width = Self.width(size.width, left: (line - position.x).rounded(.down) - 1, line: line)
        // On the same line as the letters beside it.
        return CGRect(x: 0, y: font.descender, width: max(1, width), height: size.height)
    }

    override func image(
        for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> UIImage? {
        bounds.width < size.width ? drawn(in: bounds.size) : image
    }
}

extension UIView {
    /// Changes how it looks, and lets the change show slowly if it's one to be seen.
    func fade(_ isSlow: Bool, _ change: @escaping () -> Void) {
        guard isSlow, window != nil else { return change() }
        UIView.transition(
            with: self, duration: Tempo.swap, options: [.transitionCrossDissolve, .allowUserInteraction],
            animations: change)
    }
}

extension UIApplication {
    /// Puts the keyboard away, whatever field has it.
    static func stopWriting() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// Whether there's something to write in at this place of the window in front.
    static func isField(at point: CGPoint) -> Bool {
        let windows = shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return false }
        let views = sequence(first: window.hitTest(point, with: nil)) { $0?.superview }.prefix { $0 != nil }
        return views.contains { $0 is UITextField || ($0 as? UITextView)?.isEditable == true }
    }
}
