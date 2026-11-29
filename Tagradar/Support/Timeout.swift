import Foundation

/// `operation`'s result, or nil once `timeout` has passed. Unlike a task group, which waits for
/// every child, this returns at the deadline even when the operation ignores cancellation (a shared
/// in-flight request, say); the operation is left to finish in the background.
@MainActor
func withTimeout<Value: Sendable>(
    _ timeout: Duration, operation: @escaping @MainActor () async -> Value?
) async -> Value? {
    let answer = Once<Value?>()
    return await withCheckedContinuation { continuation in
        answer.continuation = continuation
        let timer = Task {
            try? await Task.sleep(for: timeout)
            answer.resume(with: nil)
        }
        Task {
            let value = await operation()
            timer.cancel()
            answer.resume(with: value)
        }
    }
}

/// Resumes a continuation with the first value given and ignores the rest.
@MainActor
private final class Once<Value: Sendable> {
    var continuation: CheckedContinuation<Value, Never>?

    func resume(with value: Value) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
