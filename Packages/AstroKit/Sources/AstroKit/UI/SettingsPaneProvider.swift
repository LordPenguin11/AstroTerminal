// SettingsPaneProvider — stub for optional settings pane slot.
//
// AstroKit MUST NOT import SwiftUI or AppKit.

/// Provides a pane for the Settings window.
public protocol SettingsPaneProvider: Sendable {
    /// Human-readable pane title shown in the sidebar of the Settings window.
    var paneTitle: String { get }

    /// A factory that produces the settings view as `Any`.
    var viewFactory: @Sendable () -> Any { get }
}
