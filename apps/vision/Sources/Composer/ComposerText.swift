import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Where the message is written: a text view of the system's, so the keyboard,
/// dictation, Scribble and the editing menu work as anywhere else.
struct ComposerText: UIViewRepresentable {
    let composer: PageComposer
    let draft: PageComposer.Draft
    let focusRequest: PageComposer.FocusRequest
    let insertion: PageComposer.Insertion
    let placeholder: String
    let isEditable: Bool
    /// Whether to show one line, however long the text is.
    let isCollapsed: Bool
    let maximumHeight: Double

    func makeCoordinator() -> Coordinator { Coordinator(composer: composer) }

    func makeUIView(context: Context) -> ComposerTextView {
        let view = ComposerTextView()
        view.delegate = context.coordinator
        view.composer = composer
        // The page only tells of a draft again once it's another one.
        if let written = composer.written { context.coordinator.show(written, in: view) }
        return view
    }

    func updateUIView(_ view: ComposerTextView, context: Context) {
        view.placeholder = placeholder
        // Setting it, even to the same, interrupts the tap that starts editing.
        if view.isEditable != isEditable { view.isEditable = isEditable }
        view.isCollapsed = isCollapsed
        context.coordinator.show(draft, in: view)
        context.coordinator.follow(focusRequest, in: view)
        context.coordinator.follow(insertion, in: view)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView view: ComposerTextView, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let fitting = view.sizeThatFits(CGSize(width: width, height: .infinity)).height
        let minimum = (view.lineHeight + view.verticalInsets).rounded(.up)
        let maximum = max(maximumHeight, minimum)
        view.isScrollEnabled = fitting > maximum
        return CGSize(width: width, height: min(max(fitting.rounded(.up), minimum), maximum))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        private let composer: PageComposer
        private var version = -1
        private var focusCount = 0
        private var insertionCount = 0
        private var isShowing = false

        init(composer: PageComposer) {
            self.composer = composer
            focusCount = composer.focusRequest.count
            insertionCount = composer.insertion.count
        }

        /// Shows what the page set, which it only tells about when that isn't
        /// what was typed here.
        func show(_ draft: PageComposer.Draft, in view: ComposerTextView) {
            guard draft.version != version else { return }
            version = draft.version
            isShowing = true
            defer { isShowing = false }
            view.show(draft.parts, from: draft.from, to: draft.to)
        }

        func follow(_ request: PageComposer.FocusRequest, in view: ComposerTextView) {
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

        /// Writes as the person would, so that the page suggests what goes there.
        func follow(_ insertion: PageComposer.Insertion, in view: ComposerTextView) {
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
            // There's no aiming at a place in one line of a longer text, so
            // it goes on from the end.
            if (view as? ComposerTextView)?.isCollapsed == true {
                Task { view.selectedRange = NSRange(location: view.textStorage.length, length: 0) }
            }
            composer.began()
            let range = view.selectedRange
            composer.select(from: range.location, to: range.upperBound)
        }

        func textViewDidEndEditing(_ view: UITextView) { composer.ended() }

        func textViewDidChange(_ view: UITextView) {
            guard !isShowing, let view = view as? ComposerTextView else { return }
            view.updatePlaceholder()
            // Half-written characters aren't the page's business yet.
            guard view.markedTextRange == nil else { return }
            let range = view.selectedRange
            composer.edit(view.parts, from: range.location, to: range.upperBound)
        }

        func textViewDidChangeSelection(_ view: UITextView) {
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
    var composer: PageComposer?
    var placeholder = "" { didSet { if placeholder != oldValue { updatePlaceholder() } } }
    var isCollapsed = false {
        didSet {
            guard isCollapsed != oldValue else { return }
            textContainer.maximumNumberOfLines = isCollapsed ? 1 : 0
            textContainer.lineBreakMode = isCollapsed ? .byTruncatingTail : .byWordWrapping
            invalidateIntrinsicContentSize()
        }
    }
    private let hint = UILabel()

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
        hint.frame = CGRect(
            x: 0, y: textContainerInset.top, width: bounds.width, height: lineHeight)
    }

    func updatePlaceholder() {
        hint.text = placeholder
        hint.isHidden = textStorage.length > 0
        accessibilityLabel = placeholder
    }

    // MARK: - Parts

    private var plain: [NSAttributedString.Key: Any] {
        [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label]
    }

    var parts: [PageComposer.Part] {
        var parts: [PageComposer.Part] = []
        let text = textStorage.string as NSString
        textStorage.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: textStorage.length)
        ) { value, range, _ in
            if let mention = value as? MentionAttachment {
                parts.append(.mention(json: mention.json, label: mention.label))
            } else {
                parts.append(.text(text.substring(with: range)))
            }
        }
        return parts
    }

    func show(_ parts: [PageComposer.Part], from: Int, to: Int) {
        let text = NSMutableAttributedString()
        for part in parts {
            switch part {
            case .text(let string):
                text.append(NSAttributedString(string: string, attributes: plain))
            case .mention(let json, let label):
                text.append(
                    NSAttributedString(
                        attachment: MentionAttachment(json: json, label: label),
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
            mention.draw(with: traitCollection)
            textStorage.edited(.editedAttributes, range: range, changeInLength: 0)
        }
    }

    // MARK: - Pasting

    private var pastesImages: Bool {
        UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), pastesImages { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard pastesImages, let composer else { return super.paste(sender) }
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

    /// A keyboard with real keys does what it does in the page: Return sends,
    /// the arrows go through suggestions and earlier messages, and shortcuts
    /// that aren't about text are bb's.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let kept = presses.filter { press in
            guard let key = press.key else { return true }
            return !passOn(
                key.keyCode, modifiers: key.modifierFlags,
                character: key.charactersIgnoringModifiers)
        }
        if !kept.isEmpty { super.pressesBegan(kept, with: event) }
    }

    private static let editing = Set("abcefiuvxz")

    /// Whether the key was the page's.
    func passOn(
        _ code: UIKeyboardHIDUsage, modifiers: UIKeyModifierFlags, character: String
    ) -> Bool {
        guard let composer, let state = composer.state, markedTextRange == nil else { return false }
        let modifiers = modifiers.intersection([.command, .control, .alternate, .shift])
        switch code {
        case .keyboardReturnOrEnter where modifiers.isEmpty:
            state.isSuggesting ? composer.key("Enter") : composer.submit()
        case .keyboardReturnOrEnter where modifiers == .command:
            // Whatever the button says, this goes into the running answer.
            if !composer.steer() { composer.key("Enter", modifiers: ["metaKey": true]) }
        case .keyboardTab where state.isSuggesting: composer.key("Tab")
        case .keyboardEscape: composer.key("Escape")
        case .keyboardUpArrow where modifiers.isEmpty && (state.isSuggesting || isAtStart):
            composer.key("ArrowUp")
        case .keyboardDownArrow where modifiers.isEmpty && (state.isSuggesting || isAtEnd):
            composer.key("ArrowDown")
        default:
            guard modifiers.contains(.command),
                let character = character.lowercased().first,
                character.isLetter, !Self.editing.contains(character)
            else { return false }
            composer.key(
                String(character),
                modifiers: [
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
    private var isAtEnd: Bool {
        selectedRange == NSRange(location: textStorage.length, length: 0)
    }
}

/// Something in the text that isn't text, such as the mention of a file.
final class MentionAttachment: NSTextAttachment {
    let json: String
    let label: String

    @MainActor
    init(json: String, label: String) {
        self.json = json
        self.label = label
        super.init(data: nil, ofType: nil)
        accessibilityLabel = label
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func draw(with traits: UITraitCollection) {
        let font = UIFont.preferredFont(forTextStyle: .callout, compatibleWith: traits)
        let text = NSAttributedString(
            string: label,
            attributes: [.font: font, .foregroundColor: UIColor.label.resolvedColor(with: traits)])
        let width = min(text.size().width, 240).rounded(.up)
        let size = CGSize(width: width + 14, height: font.lineHeight.rounded(.up) + 2)
        let format = UIGraphicsImageRendererFormat(for: traits)
        image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.secondarySystemFill.resolvedColor(with: traits).setFill()
            UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 3
            ).fill()
            text.draw(
                with: CGRect(x: 7, y: 1, width: width, height: font.lineHeight),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
        bounds = CGRect(x: 0, y: font.descender - 1, width: size.width, height: size.height)
    }
}

extension PageComposer {
    /// Attaches what was pasted or dropped, as far as it's a file.
    func attach(_ providers: [NSItemProvider]) {
        Task {
            var files: [File] = []
            for provider in providers {
                guard
                    var type = provider.registeredContentTypes.first(where: {
                        !$0.isDynamic && ($0.conforms(to: .image) || $0.conforms(to: .data))
                    }), var data = await provider.data(for: type)
                else { continue }
                if SharedPicture.isNeeded(for: type),
                    let picture = await SharedPicture.converting(data)
                {
                    (data, type) = (picture.data, picture.type)
                }
                files.append(
                    File(
                        name: SharedPicture.name(provider.suggestedName, for: type),
                        type: type.preferredMIMEType ?? "application/octet-stream", data: data))
            }
            if !files.isEmpty { attach(files) }
        }
    }
}

extension NSItemProvider {
    @MainActor
    fileprivate func data(for type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(for: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
