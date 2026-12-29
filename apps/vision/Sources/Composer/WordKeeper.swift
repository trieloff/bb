import UIKit

// A debug build has it everywhere, as the tests run on a simulator.
#if targetEnvironment(macCatalyst) || DEBUG
    /// Keeps the Mac from correcting known words in a text view. It mostly doesn't ask before it
    /// does, so the word is put back. Other devices do ask, but in the same way when the person
    /// taps a word above the keyboard, and that has to stay.
    @MainActor
    final class WordKeeper {
        private let words: @MainActor () -> KnownWords
        /// Whether it's a word of a language the person writes. Those may be corrected: the
        /// keyboard has a reason then.
        private let isOrdinary: @MainActor (String) -> Bool
        private var text = ""
        /// The text as it is after the change that was last asked for.
        private var expected: String?
        private var hadSelection = false
        /// The person has the menu with other spellings, and gets the one they pick.
        private var isChoosing = false
        private var lost: Lost?

        /// A word that another took the place of.
        private struct Lost { let word, other: String, at: Int }

        init(
            _ words: @escaping @MainActor () -> KnownWords,
            isOrdinary: @escaping @MainActor (String) -> Bool = WordKeeper.isSpelled
        ) {
            self.words = words
            self.isOrdinary = isOrdinary
        }

        private static let checker = UITextChecker()
        private static let languages: [String] = {
            let written = Set(Locale.preferredLanguages.map { $0.prefix(2) })
            return UITextChecker.availableLanguages.filter { written.contains($0.prefix(2)) }
        }()

        static func isSpelled(_ word: String) -> Bool {
            let all = NSRange(location: 0, length: (word as NSString).length)
            return languages.contains {
                checker.rangeOfMisspelledWord(
                    in: word, range: all, startingAt: 0, wrap: false, language: $0
                ).location == NSNotFound
            }
        }

        /// What the view shows was put there by the app.
        func begin(with view: UITextView) {
            text = view.textStorage.string
            expected = nil
            lost = nil
            isChoosing = false
        }

        func allows(_ replacement: String, in range: NSRange, of view: UITextView) -> Bool {
            let now = view.textStorage.string as NSString
            if range.length == 0 { isChoosing = false }
            if !isChoosing, words().refuses(replacement, for: range, in: now, selected: view.selectedRange),
                !isOrdinary(now.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines))
            {
                // What was just typed may come with it, such as a space. That has to stay, so only
                // the word is put back, as if the Mac hadn't asked.
                guard KnownWords.word(in: replacement) != replacement,
                    words().lost(
                        from: now as String, to: now.replacingCharacters(in: range, with: replacement))
                        != nil
                else { return false }
                text = now as String
                expected = nil
                return true
            }
            expected = NSMaxRange(range) <= now.length
                ? now.replacingCharacters(in: range, with: replacement) : nil
            return true
        }

        func opensMenu() { isChoosing = true }

        func selected(in view: UITextView) { hadSelection = view.selectedRange.length > 0 }

        /// To call after each change. It may change the text once more.
        func changed(_ view: UITextView) {
            // Half-written characters are none yet.
            guard view.markedTextRange == nil else { return }
            let old = text
            let new = view.textStorage.string
            text = new
            let wasAsked = expected == new
            expected = nil
            guard !wasAsked, !hadSelection, !isChoosing, view.undoManager?.isUndoing != true,
                view.undoManager?.isRedoing != true,
                let (word, range) = words().lost(from: old, to: new), !isOrdinary(word)
            else { return putBack(in: view) }
            lost = Lost(word: word, other: (new as NSString).substring(with: range), at: range.location)
            // The Mac places the cursor only after this, as its own word would have it.
            Task { [weak self, weak view] in
                guard let view else { return }
                self?.putBack(in: view)
            }
        }

        /// Puts the lost word in the place of the other, wherever the cursor has got to.
        private func putBack(in view: UITextView) {
            // While characters are half-written, the next change does it.
            guard let lost, view.markedTextRange == nil else { return }
            self.lost = nil
            let now = view.textStorage.string as NSString
            let range = NSRange(location: lost.at, length: (lost.other as NSString).length)
            guard NSMaxRange(range) <= now.length, now.substring(with: range) == lost.other,
                let start = view.position(from: view.beginningOfDocument, offset: range.location),
                let end = view.position(from: start, offset: range.length),
                let place = view.textRange(from: start, to: end)
            else { return }
            let cursor = view.selectedRange
            text = now.replacingCharacters(in: range, with: lost.word)
            view.replace(place, withText: lost.word)
            if cursor.location >= NSMaxRange(range) {
                let moved = (lost.word as NSString).length - range.length
                view.selectedRange = NSRange(location: cursor.location + moved, length: cursor.length)
            }
        }
    }
#endif
