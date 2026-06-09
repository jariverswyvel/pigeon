import Foundation
@preconcurrency import GRDB

/// Bridges a GRDB `ValueObservation` to an `AsyncStream`. Each emission
/// from the observation becomes a stream element. The stream finishes
/// when the observation reports an error or when its consumer cancels.
///
/// Use this from repository `observe(...)` methods.
public func liveQueryStream<Value: Sendable>(
    observation: ValueObservation<ValueReducers.Fetch<Value>>,
    in dbReader: any DatabaseReader
) -> AsyncStream<Value> {
    AsyncStream { continuation in
        let cancellable = observation.start(
            in: dbReader,
            onError: { _ in
                continuation.finish()
            },
            onChange: { value in
                continuation.yield(value)
            }
        )
        continuation.onTermination = { _ in
            cancellable.cancel()
        }
    }
}
