import Foundation

// MARK: - EventBus

/// Typed publish/subscribe bus for decoupling features.
///
/// Each subscriber gets its own `AsyncStream<E>` scoped to a single event type.
/// Cancelling the consuming `Task` automatically unregisters the subscription via
/// `AsyncStream.onTermination`, so there are no dangling continuations.
///
/// - Note: `publish` is safe to call from any actor context — it is a non-isolated
///   actor method and Swift will hop to the actor's executor before running the body.
public actor EventBus {

    // Erased continuation box so we can store heterogeneous continuations in one map.
    // Using a protocol instead of `any Sendable` lets us yield without unsafe casts.
    private protocol AnyContinuation: Sendable {
        func finish()
    }

    private struct TypedContinuation<E: AstroEvent>: AnyContinuation {
        let continuation: AsyncStream<E>.Continuation
        func yield(_ event: E) { continuation.yield(event) }
        func finish() { continuation.finish() }
    }

    // [event-type key: [subscription UUID: erased continuation]]
    private var continuations: [ObjectIdentifier: [UUID: any AnyContinuation]] = [:]

    public init() {}

    // MARK: - Public API

    /// Returns an `AsyncStream` that receives every event of type `E` published on this bus.
    ///
    /// Each call produces an independent stream; multiple subscribers each get their own copy.
    /// The subscription is automatically removed when the consuming `Task` is cancelled.
    ///
    /// - Warning: This method registers the continuation via an unstructured `Task`, which
    ///   creates a race window: events published before the `Task` lands are silently dropped.
    ///   Callers must use `subscriberCount(for:)` as a warm-up barrier to avoid this.
    ///   Prefer `await subscribe(_:)` which eliminates the race entirely.
    @available(*, deprecated, message: "Use `await subscribe(_:)` instead")
    public func stream<E: AstroEvent>(of type: E.Type) -> AsyncStream<E> {
        let key = ObjectIdentifier(type)
        let id = UUID()
        return AsyncStream { continuation in
            // Register on the actor. We can't await inside the AsyncStream initialiser, so
            // we hop via a Task. The continuation is safe to store because AsyncStream
            // guarantees it outlives the initialiser closure.
            Task { await self.register(key: key, id: id, continuation: continuation) }
            continuation.onTermination = { _ in
                Task { await self.unregister(key: key, id: id) }
            }
        }
    }

    /// Returns an `AsyncStream` that receives every event of type `E` published on this bus.
    ///
    /// Unlike `stream(of:)`, registration happens synchronously inside the actor body before
    /// this method returns, so there is no race window: events published immediately after
    /// `await subscribe(_:)` returns are guaranteed to be delivered.
    ///
    /// Each call produces an independent stream; multiple subscribers each get their own copy.
    /// The subscription is automatically removed when the consuming `Task` is cancelled.
    public func subscribe<E: AstroEvent>(_ type: E.Type) async -> AsyncStream<E> {
        let key = ObjectIdentifier(type)
        let id = UUID()
        var registeredContinuation: AsyncStream<E>.Continuation!
        let stream = AsyncStream<E> { continuation in
            registeredContinuation = continuation
        }
        // We are already on the actor's executor (this is an async actor method),
        // so direct mutation is safe — no Task hop required.
        let box = TypedContinuation(continuation: registeredContinuation)
        continuations[key, default: [:]][id] = box
        registeredContinuation.onTermination = { [self] _ in
            // `self` is the actor (Sendable); unregister via an unstructured Task since
            // onTermination is a synchronous, non-isolated closure.
            Task { await self.unregister(key: key, id: id) }
        }
        return stream
    }

    /// Publishes `event` to all subscribers of `E.Type`.
    public func publish<E: AstroEvent>(_ event: E) {
        let key = ObjectIdentifier(E.self)
        guard let bucket = continuations[key] else { return }
        for box in bucket.values {
            // Safe: we only store `TypedContinuation<E>` under `ObjectIdentifier(E.self)`.
            (box as? TypedContinuation<E>)?.yield(event)
        }
    }

    // MARK: - Internal helpers (visible via @testable import)

    /// Returns the number of active subscribers for event type `E`.
    ///
    /// Used by tests to verify that cancelled tasks are unregistered.
    func subscriberCount<E: AstroEvent>(for type: E.Type) -> Int {
        continuations[ObjectIdentifier(type)]?.count ?? 0
    }

    // MARK: - Private

    private func register<E: AstroEvent>(
        key: ObjectIdentifier,
        id: UUID,
        continuation: AsyncStream<E>.Continuation
    ) async {
        let box = TypedContinuation(continuation: continuation)
        continuations[key, default: [:]][id] = box
    }

    private func unregister(key: ObjectIdentifier, id: UUID) async {
        continuations[key]?[id] = nil
        if continuations[key]?.isEmpty == true {
            continuations[key] = nil
        }
    }
}
