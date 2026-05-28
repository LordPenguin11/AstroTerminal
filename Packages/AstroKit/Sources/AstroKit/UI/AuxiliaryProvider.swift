// AuxiliaryProvider — stub for Phase 1–2 diff/preview auxiliary slot.
//
// AstroKit MUST NOT import SwiftUI or AppKit; the closure returning Any
// keeps the boundary clean until Task 08 finalises the type-erased view box.

/// Provides content for the auxiliary host (diff, preview — Phase 1–2).
public protocol AuxiliaryProvider: Sendable {
    /// A factory that produces the auxiliary view as `Any`.
    var viewFactory: @Sendable () -> Any { get }
}
