/// How large something has to be for a hand to meet it.
enum Reach {
    #if targetEnvironment(macCatalyst)
        /// A pointer's.
        static let hand = 30.0
        /// A button's capsule on a row, which has some of the row around it.
        static let capsule = 24.0
    #else
        /// A finger's.
        static let hand = 44.0
        static let capsule = 36.0
    #endif
}
