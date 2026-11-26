# Continuations demo

Companion code for "Continuations in Practice: What SE-0564 Split Continuations Changes".

Covers the examples that use today's APIs (`CheckedContinuation`, `withTaskCancellationHandler`, `Mutex`):

- `LegacyClient`: a callback SDK stand-in (cancellable, completes once).
- `data()`: the basic bridge.
- `ResumeOnce` + `data(timeout:)`: double-resume-safe timeout.
- `CancellableFetch` + `cancellableData()`: cancellation coordinated with registration and completion.

Run: `swift test` (Swift 6.x, macOS 15 / iOS 18 for `Mutex`).
The test suite includes 400 racing runs (timeout vs completion, cancel vs completion).

The SE-0528 / SE-0564 examples in the article need a newer toolchain and runtime and are not part of this package.
