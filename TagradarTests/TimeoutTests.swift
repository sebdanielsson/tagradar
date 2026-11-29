@testable import Tagradar
import Testing

@MainActor
@Suite("A result or nothing by the deadline")
struct TimeoutTests {
    @Test("Returns the value when it comes in time")
    func inTime() async {
        #expect(await withTimeout(.seconds(5)) { 7 } == 7)
    }

    @Test("Returns nil at the deadline even when the work ignores cancellation")
    func deadlineHolds() async {
        let clock = ContinuousClock()
        let start = clock.now
        // Awaiting an unstructured task's value does not pass cancellation on, as with a shared
        // in-flight request.
        let value = await withTimeout(.milliseconds(100)) {
            await Task { () -> Int? in
                try? await Task.sleep(for: .seconds(3))
                return 7
            }.value
        }
        #expect(value == nil)
        #expect(clock.now - start < .seconds(2))
    }
}
