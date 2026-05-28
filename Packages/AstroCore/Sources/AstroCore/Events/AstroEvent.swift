/// Marker protocol for all typed events on the EventBus.
///
/// Every event is its own `Sendable` value type (struct). This ensures Swift 6 strict
/// concurrency is satisfied without `@unchecked Sendable` anywhere.
public protocol AstroEvent: Sendable {}
