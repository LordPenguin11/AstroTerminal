// QuickCommandProvider — stub for palette section providers (e.g. files in Phase 1).
//
// AstroKit MUST NOT import SwiftUI or AppKit.

/// Supplies an additional section to the Quick Command palette.
public protocol QuickCommandProvider: Sendable {
    /// Section heading displayed in the palette.
    var sectionTitle: String { get }

    /// A factory that produces the palette section view as `Any`.
    var viewFactory: @Sendable () -> Any { get }
}
