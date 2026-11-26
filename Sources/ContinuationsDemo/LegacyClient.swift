import Foundation

public enum SDKError: Error, Equatable, Sendable {
    case cancelled
    case timedOut
    case server(Int)
}

/// A cancellable handle, the shape many callback SDKs return.
public final class SDKRequest: Sendable {
    private let onCancel: @Sendable () -> Void
    init(onCancel: @escaping @Sendable () -> Void) { self.onCancel = onCancel }
    public func cancel() { onCancel() }
}

/// A stand-in for a callback-based SDK. It calls `completion` exactly once,
/// on a background queue, after `delay`, unless cancelled first. When it is
/// cancelled it calls `completion` with `.cancelled`, as many real SDKs do.
public final class LegacyClient: Sendable {
    public let delay: Duration
    public let result: Result<Data, SDKError>

    public init(delay: Duration = .milliseconds(50), result: Result<Data, SDKError> = .success(Data("ok".utf8))) {
        self.delay = delay
        self.result = result
    }

    @discardableResult
    public func fetchData(completion: @escaping @Sendable (Result<Data, SDKError>) -> Void) -> SDKRequest {
        let state = OneShotCallback(completion)
        let request = SDKRequest { state.fire(.failure(.cancelled)) }
        let nanos = UInt64(delay.components.attoseconds / 1_000_000_000) + UInt64(delay.components.seconds) * 1_000_000_000
        DispatchQueue.global().asyncAfter(deadline: .now() + .nanoseconds(Int(nanos))) { [result] in
            state.fire(result)
        }
        return request
    }
}

/// Makes the SDK call its completion once even when cancel and finish race.
final class OneShotCallback: Sendable {
    private let lock = NSLock()
    nonisolated(unsafe) private var completion: (@Sendable (Result<Data, SDKError>) -> Void)?
    init(_ completion: @escaping @Sendable (Result<Data, SDKError>) -> Void) { self.completion = completion }
    func fire(_ result: Result<Data, SDKError>) {
        lock.lock(); let c = completion; completion = nil; lock.unlock()
        c?(result)
    }
}
