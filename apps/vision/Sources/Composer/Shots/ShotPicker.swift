#if !targetEnvironment(macCatalyst)
    @preconcurrency import PhotosUI
    import SwiftUI

    /// The latest screenshots and recordings of the screen in the person's photos. The system
    /// shows them, in a process of its own: the app needs no permission, sees none of them, and
    /// is only given those that are chosen.
    struct ShotPicker: UIViewControllerRepresentable {
        let composer: Composer
        /// Those that go along with the message.
        let chosen: Set<String>

        func makeCoordinator() -> Coordinator { Coordinator(composer: composer) }

        func makeUIViewController(context: Context) -> PHPickerViewController {
            // With the library, it says which one is which.
            var configuration = PHPickerConfiguration(photoLibrary: .shared())
            configuration.filter = .any(of: [.screenshots, .screenRecordings])
            configuration.mode = .compact
            configuration.selection = .continuous
            configuration.selectionLimit = 0
            configuration.preferredAssetRepresentationMode = .current
            configuration.edgesWithoutContentMargins = .all
            configuration.disabledCapabilities = [
                .search, .stagingArea, .collectionNavigation, .selectionActions,
            ]
            configuration.preselectedAssetIdentifiers = Array(chosen)
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = context.coordinator
            picker.view.backgroundColor = .clear
            context.coordinator.marked = chosen
            return picker
        }

        /// One may have been taken out in the box, or not have got to the server.
        func updateUIViewController(_ picker: PHPickerViewController, context: Context) {
            let gone = context.coordinator.marked.subtracting(chosen)
            guard !gone.isEmpty else { return }
            context.coordinator.marked.subtract(gone)
            picker.deselectAssets(withIdentifiers: Array(gone))
        }

        @MainActor
        final class Coordinator: PHPickerViewControllerDelegate {
            private let composer: Composer
            /// What the picker has a mark on.
            var marked: Set<String> = []

            init(composer: Composer) { self.composer = composer }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                let shots = results.compactMap { result in
                    result.assetIdentifier.map { (id: $0, provider: result.itemProvider) }
                }
                marked = Set(shots.map(\.id))
                composer.follow(shots: shots)
            }
        }
    }
#endif
