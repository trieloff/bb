import Foundation
import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What the message box does without a server.
@MainActor
struct ComposerTests {
    private let settings: UserDefaults
    private let server: PromptServer
    private let thread = MessageBox.Place.thread(
        ThreadReference(profileID: "p", threadID: "thr_1", projectID: "proj_1"))

    init() {
        let name = "ComposerTests-\(UUID().uuidString)"
        settings = UserDefaults(suiteName: name)!
        settings.removePersistentDomain(forName: name)
        let model = AppModel(defaults: settings, credentials: CredentialStore(service: "ComposerTests"))
        server = PromptServer(
            session: model.session(
                for: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)))
    }

    private func composer(_ page: @escaping DraftStore.Page = { _, _ in nil }) -> Composer {
        Composer(
            place: thread, server: server, drafts: DraftStore(server: "p", settings: settings), page: page)
    }

    private func write(_ text: String, in composer: Composer) {
        composer.edit([.text(text)], from: text.utf16.count, to: text.utf16.count)
    }

    // MARK: - The button

    /// It only looked so once, and said otherwise to who can't see it.
    @Test func canOnlyBeTappedWithSomethingToSend() async throws {
        let model = AppModel(defaults: settings, credentials: CredentialStore(service: "ComposerTests"))
        let shell = WebShell(
            profile: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct),
            path: "/", model: model, style: PageStyle(usesGlass: false))
        let composer = composer()
        let staged = try StagedWindow(size: CGSize(width: 200, height: 200))
        staged.window.rootViewController = UIHostingController(
            rootView: SendButton(shell: shell, composer: composer))
        staged.window.isHidden = false
        staged.window.layoutIfNeeded()
        let button = try #require(self.button(in: staged.window))
        for text in ["", "One", ""] {
            write(text, in: composer)
            #expect(await soon { button.isEnabled == !text.isEmpty })
        }
    }

    private func button(in view: UIView) -> BoxButton? {
        view as? BoxButton ?? view.subviews.lazy.compactMap { button(in: $0) }.first
    }

    // MARK: - Drafts

    @Test func goesOnWithWhatWasWritten() {
        let first = composer()
        write("One", in: first)
        first.saveNow()
        let next = composer()
        #expect(next.shown.parts == [.text("One")] && next.shown.from == 3 && next.hasMessage)
    }

    @Test func sharesItsDraftWithThePage() async throws {
        var given: [String] = []
        let composer = composer { function, arguments in
            given.append(([function] + arguments.map { "\($0)" }).joined(separator: " "))
            return true
        }
        write("One", in: composer)
        await composer.meetPage()
        _ = await soon { !given.isEmpty }
        #expect(
            given == [
                #"setDraft bb.promptbox.contents-proj_1-thr_1-3 {"attachments":[],"text":"One"}"#
            ])
    }

    @Test func takesThePagesDraftWithNoneOfItsOwn() async {
        let composer = composer { function, _ in
            function == "draft" ? #"{"text":"From the page"}"# : true
        }
        await composer.meetPage()
        #expect(composer.message.words == "From the page")
    }

    @Test func hearsWhatAPluginChanges() {
        let composer = composer()
        let key = DraftStore.key(project: "proj_1", thread: "thr_1")
        composer.hear(#"{"text":"Better"}"#, under: "bb.promptbox.contents-proj_1-thr_2-3")
        #expect(!composer.hasMessage)
        composer.hear(#"{"text":"Better"}"#, under: key)
        #expect(composer.message.words == "Better")
        // What the person writes counts more.
        write("Mine", in: composer)
        composer.hear(nil, under: key)
        #expect(composer.message.words == "Mine")
    }

    // MARK: - Quotes

    @Test func keepsQuotesApartFromTheText() {
        let composer = composer()
        composer.quote("One\nTwo")
        #expect(composer.quotes.map(\.text) == ["One\nTwo"] && composer.shown.parts.isEmpty)
        write("Why?", in: composer)
        #expect(composer.message.words == "> One\n> Two\n\nWhy?")
        composer.remove(composer.quotes[0])
        #expect(composer.message.words == "Why?")
        composer.suggest("And how?")
        #expect(composer.message.words == "Why?\nAnd how?")
    }

    // MARK: - The keyboard

    @Test func givesTheKeyboardBackToWhoeverWasWriting() {
        let composer = composer()
        composer.began()
        composer.interrupt()
        #expect(!composer.focusRequest.isFocused && composer.isLeaving)
        composer.follow(.files, isOpen: true)
        composer.ended()
        composer.follow(.files, isOpen: false)
        #expect(composer.focusRequest.isFocused)

        // Nobody was writing.
        let other = self.composer()
        other.follow(.memory, isOpen: true)
        other.follow(.memory, isOpen: false)
        #expect(other.focusRequest.count == 0)
    }

    @Test func leavesTheKeyboardToWhatAShortcutOpens() {
        let composer = composer()
        var (keys, handedOver) = ([String](), 0)
        var time = ContinuousClock.now
        composer.now = { time }
        composer.onShortcut = { key, _ in keys.append(key) }
        composer.onHandOver = { handedOver += 1 }
        composer.began()
        composer.shortcut("k", ["metaKey": true])
        time += .milliseconds(900)
        composer.follow(.page, isOpen: true)
        #expect(keys == ["k"] && handedOver == 1 && !composer.focusRequest.isFocused)

        // What opens later came of something else.
        composer.follow(.page, isOpen: false)
        composer.began()
        time += .milliseconds(100)
        composer.follow(.page, isOpen: true)
        #expect(handedOver == 1 && !composer.focusRequest.isFocused)
    }

    @Test func knowsForAMomentThatAMenuWasOpen() {
        let composer = composer()
        var time = ContinuousClock.now
        composer.now = { time }
        #expect(!composer.hasMenu)
        composer.follow(.menu, isOpen: true)
        time += .seconds(10)
        #expect(composer.hasMenu)
        composer.follow(.menu, isOpen: false)
        time += .milliseconds(400)
        #expect(composer.hasMenu)
        time += .milliseconds(100)
        #expect(!composer.hasMenu)
    }

    @Test func takesTheKeyboardIfItComesSoonEnough() {
        let composer = composer()
        var time = ContinuousClock.now
        composer.now = { time }
        #expect(!composer.isExpected)
        composer.expectWriting()
        time += .milliseconds(2900)
        #expect(composer.isExpected)
        time += .milliseconds(100)
        #expect(!composer.isExpected)
    }

    // MARK: - Suggestions

    private func suggest(_ titles: String..., to composer: Composer) {
        let items = titles.map {
            PromptSuggestions.Item(
                id: $0, title: $0, detail: nil, icon: "File", text: "@\($0)",
                resource: #"{"kind":"path","label":"\#($0)"}"#, submits: false)
        }
        composer.suggestions = PromptSuggestions(
            groups: [.init(title: "Files", items: items)], current: items.first?.id)
    }

    @Test func takesASuggestion() {
        let composer = composer()
        composer.began()
        write("See @re", in: composer)
        suggest("read.md", "real.md", to: composer)
        #expect(composer.press(.down) && composer.suggestions?.current == "real.md")
        #expect(composer.press(.down) && composer.press(.up))
        #expect(composer.press(.enter))
        #expect(
            composer.shown.parts == [
                .text("See "),
                .mention(text: "@real.md", resource: #"{"kind":"path","label":"real.md"}"#, label: "real.md"),
                .text(" "),
            ])
        #expect(composer.shown.from == 6 && composer.suggestions == nil)
    }

    /// Whoever writes on and presses Return at once doesn't mean what's still there.
    @Test func takesNothingThatWasForAnotherWord() {
        let composer = composer()
        composer.began()
        write("@re", in: composer)
        suggest("read.md", to: composer)
        composer.suggestions?.about = .init(trigger: "@", query: "r", start: 0, end: 2)
        #expect(composer.press(.enter) && composer.isTaking)
        #expect(composer.shown.parts.isEmpty && composer.suggestions != nil)
        write("@rea", in: composer)
        #expect(!composer.isTaking)
    }

    @Test func leavesAWordWithoutSuggestions() {
        let composer = composer()
        composer.began()
        write("@re", in: composer)
        suggest("read.md", to: composer)
        #expect(composer.press(.escape) && composer.suggestions == nil && !composer.isLeaving)
        #expect(!composer.press(.enter))
        #expect(composer.press(.escape) && composer.isLeaving)
    }

    /// After Escape there were none at that place any more, whatever was written there.
    @Test(arguments: ["", "@"]) func suggestsAgainForAnotherWord(left: String) {
        let composer = composer()
        composer.began()
        write("@re", in: composer)
        suggest("read.md", to: composer)
        #expect(composer.press(.escape))
        write("@rea", in: composer)
        #expect(composer.declined != nil)
        write(left, in: composer)
        #expect(composer.declined == nil)
    }

    /// The box doesn't move from one thread to the next. Without its place the list had no size.
    @Test func knowsWhereTheBoxIsInEachThread() async throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 700))
        func box(of composer: Composer) -> some View {
            Color.clear.frame(width: 300, height: 50).modifier(HoldsSuggestions(composer: composer))
        }
        let (first, second) = (composer(), composer())
        let host = UIHostingController(rootView: box(of: first))
        staged.window.rootViewController = host
        staged.window.isHidden = false
        #expect(await soon { first.frame.width == 300 })
        host.rootView = box(of: second)
        #expect(await soon { second.frame == first.frame })
        // Back in a thread the box may be elsewhere by then.
        first.frame = .zero
        host.rootView = box(of: first)
        #expect(await soon { first.frame == second.frame })
    }

    /// The list stands on the box, so its first row would go up with each one that comes.
    @Test func keepsTheFirstSuggestionInItsPlace() async throws {
        let model = AppModel(defaults: settings, credentials: CredentialStore(service: "ComposerTests"))
        let shell = WebShell(
            profile: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct),
            path: "/", model: model, style: PageStyle(usesGlass: false))
        let composer = shell.composer(at: thread)
        let staged = try StagedWindow(size: CGSize(width: 400, height: 700))
        staged.window.rootViewController = UIHostingController(
            rootView: Color.clear.modifier(SuggestionPlace(shell: shell, place: thread)).environment(model))
        staged.window.isHidden = false
        composer.frame = CGRect(x: 10, y: 600, width: 380, height: 60)

        /// Where the list and its first row begin, once they rest.
        func places() async -> [Double] {
            var now: [Double] {
                scroll(in: staged.window).map { scroll in
                    [scroll.convert(scroll.bounds, to: nil).minY, scroll.convert(CGPoint.zero, to: nil).y].map(Double.init)
                } ?? []
            }
            _ = await soon { !now.isEmpty }
            await rest { now }
            return now
        }
        func show(_ count: Int, for query: String, isAll: Bool) async -> [Double] {
            let items = (0..<count).map {
                PromptSuggestions.Item(
                    id: "\($0)", title: "File \($0)", detail: nil, icon: "File", text: "", resource: "{}",
                    submits: false)
            }
            composer.suggestions = PromptSuggestions(
                groups: [.init(title: "Files", items: items)], current: "0",
                about: .init(trigger: "@", query: query, start: 0, end: query.count + 1), isAll: isAll)
            return await places()
        }

        let first = await show(1, for: "re", isAll: false)
        try #require(first.count == 2)
        // There's room for two more.
        #expect(first[0] < 600 - 3 * 50)
        #expect(await show(2, for: "re", isAll: false) == first)
        #expect(await show(8, for: "re", isAll: true) == first)
        // Another word takes what it needs. On a busy Mac it may rest a while before it moves.
        #expect(await soon { await show(8, for: "rea", isAll: true).first ?? .infinity < first[0] - 50 })
        #expect(await soon { await show(1, for: "read", isAll: true).first ?? 0 > first[0] + 50 })
    }

    private func scroll(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap { scroll(in: $0) }.first
    }

    #if os(iOS)
        /// Return as a keyboard sends it, all the way from the press.
        @Test func takesASuggestionWithARealKey() {
            let composer = composer()
            composer.began()
            write("@re", in: composer)
            suggest("read.md", to: composer)
            composer.suggestions?.about = composer.found
            let view = ComposerTextView()
            view.composer = composer
            view.pressesBegan([ReturnPress()], with: nil)
            #expect(
                composer.written.parts.first
                    == .mention(
                        text: "@read.md", resource: #"{"kind":"path","label":"read.md"}"#,
                        label: "read.md"))
            #expect(composer.suggestions == nil)
        }

        private final class ReturnPress: UIPress {
            private final class Key: UIKey {
                override var keyCode: UIKeyboardHIDUsage { .keyboardReturnOrEnter }
                override var modifierFlags: UIKeyModifierFlags { [] }
                override var charactersIgnoringModifiers: String { "\r" }
            }

            override var key: UIKey? { Key() }
        }

        @Test func leavesKeysForWritingAlone() {
            let composer = composer()
            var keys: [String] = []
            composer.onShortcut = { key, modifiers in
                keys.append(([key] + modifiers.filter(\.value).keys.sorted()).joined(separator: " "))
            }
            let view = ComposerTextView()
            view.composer = composer
            #expect(view.take(.keyboardJ, modifiers: .command, character: "j"))
            #expect(view.take(.keyboardO, modifiers: [.command, .shift], character: "O"))
            #expect(keys == ["j metaKey", "o metaKey shiftKey"])
            // The app has these itself.
            #expect(!view.take(.keyboardK, modifiers: .command, character: "k"))
            #expect(!view.take(.keyboardN, modifiers: [.command, .shift], character: "N"))
            #expect(!view.take(.keyboardP, modifiers: [.command, .shift], character: "P"))
            #expect(!view.take(.keyboardS, modifiers: [.command, .control], character: "s"))
            #expect(!view.take(.keyboardReturnOrEnter, modifiers: .shift, character: "\r"))
            #expect(!view.take(.keyboardC, modifiers: .command, character: "c"))
            #expect(!view.take(.keyboardK, modifiers: [], character: "k"))
            #expect(!view.take(.keyboardTab, modifiers: [], character: "\t"))
        }

        @Test func keepsWhatStandsForAMention() {
            let view = ComposerTextView()
            let parts: [MessageDraft.Part] = [
                .text("See "), .mention(text: "@read.md", resource: "{}", label: "read.md"), .text(" now"),
            ]
            view.show(parts, from: 5, to: 5)
            #expect(view.parts == parts && view.selectedRange.location == 5)
        }
    #endif

    // MARK: - Files

    @Test func forgetsAFileTheServerCannotHave() async throws {
        let composer = composer()
        let attaching = composer.attach(MessageFile(name: "a.txt", type: "text/plain", data: Data()))
        #expect(composer.uploads.map(\.name) == ["a.txt"] && !composer.isReady)
        await attaching?.value
        #expect(composer.uploads.isEmpty && composer.attachments.isEmpty)
        #expect(composer.problem?.hasPrefix("a.txt: ") == true)
    }

    @Test func givesBackWhatCouldNotBeSent() async throws {
        let composer = composer()
        write("One", in: composer)
        composer.submit()
        #expect(await soon { composer.problem != nil && composer.message.words == "One" })
    }
}
