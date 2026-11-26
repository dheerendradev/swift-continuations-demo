import Foundation
import Synchronization

// MARK: 1. The basic bridge

extension LegacyClient {
    public func data() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            fetchData { result in
                continuation.resume(with: result)
            }
        }
    }
}

// MARK: 3. Resume exactly once, even when two callbacks race

/// Hands out a checked continuation exactly once. The first caller wins;
/// later callers get `false` and must not touch the continuation.
public final class ResumeOnce<T: Sendable, E: Error>: Sendable {
    private let state: Mutex<CheckedContinuation<T, E>?>

    public init(_ continuation: CheckedContinuation<T, E>) {
        state = Mutex(continuation)
    }

    @discardableResult
    public func resume(with result: sending Result<T, E>) -> Bool {
        // Take the continuation under the lock, resume it outside the lock.
        guard let continuation = state.withLock({ $0.take() }) else { return false }
        continuation.resume(with: result)
        return true
    }
}

extension LegacyClient {
    /// Fetch with a timeout. The completion and the timer both try to resume;
    /// `ResumeOnce` lets exactly one of them through.
    public func data(timeout: Duration) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            let once = ResumeOnce(continuation)
            let request = fetchData { result in
                once.resume(with: result.mapError { $0 as any Error })
            }
            Task {
                try? await Task.sleep(for: timeout)
                if once.resume(with: .failure(SDKError.timedOut)) {
                    request.cancel() // we won the race, so stop the SDK work
                }
            }
        }
    }
}

// MARK: 5. Cancellation, coordinated with registration and completion

/// Shared by the continuation body and the cancellation handler, so that
/// "start", "finish" and "cancel" can race without a double or missing resume.
final class CancellableFetch: Sendable {
    private enum State {
        case idle
        case cancelledBeforeStart
        case waiting(CheckedContinuation<Data, any Error>, SDKRequest?, cancelRequested: Bool)
        case finished
    }
    private let state = Mutex<State>(.idle)
    private let client: LegacyClient

    init(client: LegacyClient) { self.client = client }

    func start(_ continuation: CheckedContinuation<Data, any Error>) {
        // 1. Publish the continuation first, unless we were already cancelled.
        let cancelled = state.withLock { state -> Bool in
            if case .cancelledBeforeStart = state { state = .finished; return true }
            state = .waiting(continuation, nil, cancelRequested: false)
            return false
        }
        if cancelled {
            continuation.resume(throwing: CancellationError())
            return
        }

        // 2. Start the SDK work. Its callback may fire before this returns.
        let request = client.fetchData { [self] result in
            finish(result.mapError { $0 as any Error })
        }

        // 3. Record the request handle. If a cancel arrived in between, honour it now.
        let cancelNow = state.withLock { state -> Bool in
            guard case .waiting(let c, nil, let cancelRequested) = state else { return false }
            state = .waiting(c, request, cancelRequested: cancelRequested)
            return cancelRequested
        }
        if cancelNow { request.cancel() }
    }

    func finish(_ result: Result<Data, any Error>) {
        let continuation = state.withLock { state -> CheckedContinuation<Data, any Error>? in
            guard case .waiting(let c, _, _) = state else { return nil }
            state = .finished
            return c
        }
        continuation?.resume(with: result) // resume outside the lock
    }

    func cancel() {
        let request = state.withLock { state -> SDKRequest? in
            switch state {
            case .idle:
                state = .cancelledBeforeStart
                return nil
            case .waiting(let c, nil, _):
                state = .waiting(c, nil, cancelRequested: true) // start() will cancel
                return nil
            case .waiting(_, let request?, _):
                return request // the SDK reports .cancelled through finish()
            case .cancelledBeforeStart, .finished:
                return nil
            }
        }
        request?.cancel()
    }
}

extension LegacyClient {
    public func cancellableData() async throws -> Data {
        let fetch = CancellableFetch(client: self)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                fetch.start(continuation)
            }
        } onCancel: {
            fetch.cancel()
        }
    }
}
