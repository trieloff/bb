/// The room that a window's own three buttons take on the Mac, where they lie over
/// what's in it.
enum WindowButtons {
    #if targetEnvironment(macCatalyst)
        static let width = 78.0
    #else
        static let width = 0.0
    #endif
}
