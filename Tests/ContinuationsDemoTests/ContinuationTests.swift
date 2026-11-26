import Foundation
import Testing
@testable import ContinuationsDemo

@Suite struct ContinuationTests {
    @Test func basicBridgeReturnsData() async throws {
        let data = try await LegacyClient().data()
        #expect(String(decoding: data, as: UTF8.self) == "ok")
    }

    @Test func basicBridgePropagatesError() async {
        await #expect(throws: SDKError.server(500)) {
            try await LegacyClient(result: .failure(.server(500))).data()
        }
    }

    @Test func completionWinsBeforeTimeout() async throws {
        let data = try await LegacyClient(delay: .milliseconds(10)).data(timeout: .seconds(2))
        #expect(data == Data("ok".utf8))
    }

    @Test func timeoutWinsAndOnlyOneResumeHappens() async {
        // Completion arrives after the timeout; without ResumeOnce this would
        // resume twice and CheckedContinuation would trap.
        await #expect(throws: SDKError.timedOut) {
            try await LegacyClient(delay: .milliseconds(300)).data(timeout: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(400)) // let the late callback fire
    }

    @Test(arguments: 0..<200) func raceTimeoutAndCompletion(_ i: Int) async {
        // Both paths fire at nearly the same moment, many times.
        _ = try? await LegacyClient(delay: .milliseconds(5)).data(timeout: .milliseconds(5))
    }

    @Test func cancellingWhileWaitingCancelsTheRequest() async {
        let task = Task { try await LegacyClient(delay: .seconds(5)).cancellableData() }
        try? await Task.sleep(for: .milliseconds(20))
        task.cancel()
        await #expect(throws: SDKError.cancelled) { try await task.value }
    }

    @Test func alreadyCancelledTaskNeverStartsTheRequest() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await LegacyClient(delay: .seconds(5)).cancellableData()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test(arguments: 0..<200) func raceCancelAndCompletion(_ i: Int) async {
        let task = Task { try await LegacyClient(delay: .milliseconds(1)).cancellableData() }
        if i.isMultiple(of: 2) { await Task.yield() }
        task.cancel()
        _ = try? await task.value // must neither hang nor trap
    }
}
