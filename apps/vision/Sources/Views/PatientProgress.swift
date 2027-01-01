import SwiftUI

/// For what takes its time by itself: it only shows once that's long enough to wonder. What
/// someone tapped answers there instead.
struct PatientProgress: View {
    @State private var isLong = false

    var body: some View {
        ProgressView().opacity(isLong ? 1 : 0)
            .task {
                guard (try? await Task.sleep(for: Tempo.patience)) != nil else { return }
                withAnimation(.quick) { isLong = true }
            }
    }
}
