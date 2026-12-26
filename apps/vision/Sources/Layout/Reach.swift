/// How large something has to be for a hand to meet it.
enum Reach {
    #if targetEnvironment(macCatalyst)
        /// A pointer's.
        static let hand = 30.0
    #else
        /// A finger's.
        static let hand = 44.0
    #endif
}
