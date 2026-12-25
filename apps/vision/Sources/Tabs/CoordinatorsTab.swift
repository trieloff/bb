import SwiftUI

/// The coordinators the Decisions plugin knows, with their threads.
struct CoordinatorsTab: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .coordinators) { _ in
            ThreadList(tab: .coordinators, lists: \.shelf.isOfCoordinators) {
                ContentUnavailableView(
                    "No coordinators", systemImage: AppTab.coordinators.symbol,
                    description: Text(
                        model.board.decisions == nil
                            ? "They come with bb's Decisions plugin, which this server doesn't have."
                            : "Make one from a thread's menu."))
            }
        }
    }
}
