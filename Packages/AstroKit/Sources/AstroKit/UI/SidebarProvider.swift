// SidebarProvider — stub for Phase 1+ sidebar slot.
//
// Concrete view implementations land in feature packages.
// AstroKit MUST NOT import SwiftUI or AppKit; the closure returning Any
// keeps the boundary clean until Task 08 finalises the type-erased view box.

/// Provides content for the sidebar host (Phase 1+).
///
/// Return an `Any` factory so `AstroTerminalUI` can cast to `AnyView`
/// without AstroKit importing SwiftUI.
public protocol SidebarProvider: Sendable {
    /// A factory that produces the sidebar view as `Any`.
    /// `AstroTerminalUI` is responsible for the cast.
    var viewFactory: @Sendable () -> Any { get }
}
