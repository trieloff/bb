/// What came to wait since it was last looked at, for VoiceOver to say so once. All that waited
/// at the first look was there before.
struct Arrivals {
    private var known: Set<Attention.Entry.ID>?

    /// What there is to say of it; nil for nothing, which is so nearly every time.
    mutating func news(in attention: Attention) -> String? {
        let ids = Set(attention.entries.map(\.id))
        guard let known else {
            known = ids
            return nil
        }
        // One that comes back, as when its answer is taken back, isn't new.
        self.known = known.union(ids)
        let new = attention.entries.filter { !known.contains($0.id) && $0.kind.asks }
            .sorted(by: Attention.Entry.comesBefore)
        guard let first = new.first else { return nil }
        return new.count == 1 ? "\(first.headline): \(first.short ?? first.text)" : "\(new.count) new questions"
    }
}

extension Attention.Entry.Kind {
    /// Whether an agent wants something and waits for it.
    fileprivate var asks: Bool {
        switch self {
        case .question, .secret, .approval, .plan: true
        case .stuck, .failed, .ready, .loose: false
        }
    }
}
