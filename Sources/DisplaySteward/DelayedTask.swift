import Foundation

/// A cancellable one-shot closure scheduled on the main queue.
/// Scheduling again replaces (and cancels) the previously pending run.
final class DelayedTask {
    private var workItem: DispatchWorkItem?

    func schedule(after delay: TimeInterval, _ body: @escaping () -> Void) {
        cancel()
        let item = DispatchWorkItem(block: body)
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        workItem?.cancel()
        workItem = nil
    }
}
