import SwiftUI

/// A design that's open large.
struct OpenDesign: Identifiable {
    let id = UUID()
    let focus: InboxFocus
    let entry: Attention.Entry
    let index: Int

    @MainActor
    var isWaiting: Bool { focus.stops.contains { $0.entries.contains { $0.id == entry.id } } }
}

/// A design in a window of its own, beside the question it's for. The system hides
/// its drawing tools behind anything that covers a window.
struct DesignWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            if let design = model.openDesign {
                DesignScreen(focus: design.focus, entry: design.entry, index: design.index)
                    .id(design.id)
                    .onDisappear {
                        // Another one may be open by now.
                        if model.openDesign?.id == design.id { model.openDesign = nil }
                    }
            }
        }
        .onChange(of: model.openDesign?.isWaiting == true, initial: true) { _, isWaiting in
            if !isWaiting { dismiss() }
        }
    }
}

/// Opens it for what's shown here.
struct OpensDesigns: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let focus: InboxFocus

    func body(content: Content) -> some View {
        content.onChange(of: focus.sheet?.isLarge == true) {
            guard case .pictures(let entry, let index) = focus.sheet else { return }
            focus.sheet = nil
            model.openDesign = OpenDesign(focus: focus, entry: entry, index: index)
            openWindow(id: WindowID.design, value: RoomKey.only)
        }
    }
}
