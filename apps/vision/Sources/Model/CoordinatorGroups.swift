/// The coordinators by who has to do something next. Each is in one group only, the first that
/// fits, and keeps the order it came in.
struct CoordinatorGroups: Equatable {
    /// Something in them waits for the person, whatever else goes on.
    var forYou: [ThreadFamily] = []
    /// They work, or somebody does for them.
    var atWork: [ThreadFamily] = []
    /// Their projects have something open.
    var waiting: [ThreadFamily] = []
    var quiet: [ThreadFamily] = []

    init(
        _ families: [ThreadFamily], _ coordinators: [String: Coordinator],
        signs: [String: Attention.Entry.Kind]
    ) {
        for family in families {
            let coordinator = coordinators[family.id]
            if signs[family.id] != nil {
                forYou.append(family)
            } else if family.isWorking || (coordinator?.openThreads ?? 0) > 0 {
                atWork.append(family)
            } else if (coordinator?.load ?? 0) > 0 {
                waiting.append(family)
            } else {
                quiet.append(family)
            }
        }
    }

    /// As they're listed.
    var all: [ThreadFamily] { forYou + atWork + waiting + quiet }

    /// How many each row of the list has, by section: those who wait or are quiet share one.
    var sections: [[Int]] {
        [
            forYou.map { _ in 1 }, atWork.map { _ in 1 }, waiting.isEmpty ? [] : [waiting.count],
            quiet.isEmpty ? [] : [quiet.count],
        ].filter { !$0.isEmpty }
    }
}
