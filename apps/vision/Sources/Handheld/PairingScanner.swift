#if !targetEnvironment(macCatalyst)
    import AVFoundation
    import SwiftUI
    import VisionKit

    /// Scans the QR code bb shows for pairing, where the device has a camera for it.
    struct PairingScanButton: View {
        let onScan: (String) -> Void
        @State private var isScanning = false

        var body: some View {
            if DataScannerViewController.isSupported {
                Button("Scan QR code", systemImage: "qrcode.viewfinder") { isScanning = true }
                    .presentsCover(isPresented: $isScanning) {
                        ScannerScreen { code in
                            isScanning = false
                            onScan(code)
                        }
                    }
            }
        }
    }

    private struct ScannerScreen: View {
        @Environment(\.dismiss) private var dismiss
        let onScan: (String) -> Void
        @State private var problem: String?

        var body: some View {
            NavigationStack {
                Group {
                    if let problem {
                        ContentUnavailableView(
                            "The camera isn't available", systemImage: "camera.badge.ellipsis",
                            description: Text(problem))
                    } else {
                        Scanner(onScan: onScan) { problem = $0 }.ignoresSafeArea()
                    }
                }
                .navigationTitle("Scan code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
    }

    private struct Scanner: UIViewControllerRepresentable {
        let onScan: (String) -> Void
        let onProblem: (String) -> Void

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
            context.coordinator.scanner = self
            guard !scanner.isScanning else { return }
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                    onProblem("Allow it in Settings, or type the code.")
                    return
                }
                do {
                    try scanner.startScanning()
                } catch {
                    onProblem("It didn't start. Type the code.")
                }
            }
        }

        static func dismantleUIViewController(
            _ scanner: DataScannerViewController, coordinator: Coordinator
        ) {
            scanner.stopScanning()
        }

        func makeCoordinator() -> Coordinator { Coordinator(scanner: self) }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            var scanner: Scanner
            private var hasScanned = false

            init(scanner: Scanner) { self.scanner = scanner }

            func dataScanner(
                _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                allItems: [RecognizedItem]
            ) {
                guard !hasScanned else { return }
                for case .barcode(let barcode) in addedItems {
                    guard let code = barcode.payloadStringValue else { continue }
                    hasScanned = true
                    scanner.onScan(code)
                    return
                }
            }

            func dataScanner(
                _ dataScanner: DataScannerViewController,
                becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
            ) {
                scanner.onProblem("It’s in use, or not allowed for \(Word.app).")
            }
        }
    }
#endif
