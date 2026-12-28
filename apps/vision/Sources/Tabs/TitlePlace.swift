import SwiftUI

/// What the person did last and can still take back, or why it didn't work.
enum Said: Equatable {
    case done(String, isAnswer: Bool)
    case failed(String)

    @MainActor
    init?(_ board: ThreadBoard) {
        if let failure = board.desk.failure {
            self = .failed(failure.reason)
        } else if let answer = board.desk.undoable {
            self = .done(answer.text, isAnswer: true)
        } else if let change = board.undoable {
            self = .done(change.message, isAnswer: false)
        } else {
            return nil
        }
    }

    var text: String {
        switch self {
        case .done(let text, _), .failed(let text): text
        }
    }
}

/// A title, or in its place what was done, for as long as it can be taken back.
/// The rest of a bar stays where it is.
struct TitlePlace<Title: View>: View {
    @Environment(AppModel.self) private var model
    /// Whether it's this title that makes way; beside a list it's told there.
    var says = true
    @ViewBuilder let title: Title

    var body: some View {
        if says, let said = Said(model.board) { SaidLabel(said: said) } else { title }
    }
}

struct SaidLabel: View {
    @Environment(AppModel.self) private var model
    @State private var isExplaining = false
    let said: Said

    var body: some View {
        switch said {
        case .done(let text, let isAnswer):
            UndoLabel(text: text) {
                Task {
                    if isAnswer { await model.board.desk.undo() } else { await model.board.undo() }
                }
            }
            // A bar would sooner cut it short than give it room.
            .frame(minWidth: 225, maxWidth: 300)
        case .failed(let reason):
            HStack(spacing: 8) {
                Button { isExplaining = true } label: {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityHint("Shows all of it")
                Button("Dismiss", systemImage: "xmark") { model.board.desk.failure = nil }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .font(.subheadline.bold())
            .foregroundStyle(Shade.alarming)
            .padding(.leading, 13)
            .accessibilityIdentifier("answer-failure")
            .alert("That didn't work", isPresented: $isExplaining) {
                Button("OK") { model.board.desk.failure = nil }
            } message: {
                Text(reason)
            }
        }
    }
}

/// The same where the window's bars run down the side and there's no thread with a title:
/// in the place of the list's, which `ListBar` leaves empty meanwhile.
struct SaidOverlay: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide

    func body(content: Content) -> some View {
        let hasList = places.isStacked || places.showsList
        content.overlay(alignment: hasList ? .topLeading : .top) {
            if barsRunDownSide, !places.isOnShow(in: places.tab), let said = Said(model.board) {
                SaidLabel(said: said).floatingGlass(in: .capsule)
                    .padding(.horizontal, 16)
                    // At the height of the list's title, as `SideTitle` is.
                    .padding(.top, places.isStacked ? 8 : 24)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: Said(model.board))
    }
}

/// Has VoiceOver say what was done, which shows where nobody has just touched.
struct SaysAloud: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.modifier(SaidOverlay()).onChange(of: Said(model.board)) { _, said in
            switch said {
            case .done(let text, _):
                AccessibilityNotification.Announcement("\(text). It can be undone.").post()
            case .failed(let reason): AccessibilityNotification.Announcement(reason).post()
            case nil: break
            }
        }
    }
}
