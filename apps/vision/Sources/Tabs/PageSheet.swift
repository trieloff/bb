import SwiftUI

/// bb's pages that are no threads, over the tabs: the one for a new thread, its
/// settings and those of plugins. Whoever closes it is where they were.
struct PageSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented, onDismiss: places.sheetDidClose) {
            NavigationStack {
                Group {
                    if places.holder == .sheet { ShellSurface(shell: shell) } else { Color.clear }
                }
                .modifier(PageBar(shell: shell))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .cancel) { places.page = nil }
                    }
                    PageControls(shell: shell)
                }
            }
            #if os(iOS)
                .modifier(PalettePlace(shell: shell, isInSheet: true))
            #endif
            .modifier(TalkStage(shell: shell, isInSheet: true))
            // On the Mac a sheet doesn't get what a window gives the views in it.
            .environment(model)
            .environment(places)
            .onAppear { places.sheetDidOpen() }
            .presentationSizing(.page)
            #if os(visionOS)
                .frame(minWidth: 900, minHeight: 760)
            #endif
        }
    }

    private var isPresented: Binding<Bool> {
        Binding { places.page != nil } set: { if !$0 { places.page = nil } }
    }
}
