/// Does one thing after the other, so that the last one counts, also if an earlier one takes long.
@MainActor public final class Queue {
    private var last: Task<Void, Never>?
    private var jobs = 0
    public init() {}

    public var isBusy: Bool { jobs > 0 }

    /// Returns once the work is done, which waits for all that was asked for before it.
    public func run(_ work: @escaping () async -> Void) async {
        jobs += 1
        let before = last, task = Task {
            await before?.value
            await work()
            jobs -= 1
        }
        last = task
        await task.value
    }
}
