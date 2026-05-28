import XCTest
import AppKit
@testable import AstroTerminalUI

/// Tests for `TerminalSurfaceView.hideEmbeddedScroller(in:)`.
///
/// Why this exists: SwiftTerm's `TerminalView` always adds an `NSScroller`
/// subview pinned at its trailing edge (style `.legacy`, ~16pt wide). We hide
/// it so the SwiftUI padding wrapper can give the text uniform breathing room
/// without the scroller's offset reading as visual asymmetry.
///
/// See: task-19 continuation 2026-05-28.
@MainActor
final class TerminalSurfaceScrollerTests: XCTestCase {

    // C8: helper hides any NSScroller subview of the supplied view.

    func test_hideEmbeddedScroller_sets_isHidden_on_scroller_subviews() {
        let container = NSView(frame: .zero)
        let scroller = NSScroller(frame: .zero)
        container.addSubview(scroller)
        XCTAssertFalse(scroller.isHidden, "Precondition: scroller starts visible.")

        TerminalSurfaceView.hideEmbeddedScroller(in: container)

        XCTAssertTrue(
            scroller.isHidden,
            "After hideEmbeddedScroller(in:), the NSScroller subview must be hidden."
        )
    }

    // The helper must be a no-op when there's no scroller — guards against a
    // SwiftTerm release that removes the built-in scroller.
    func test_hideEmbeddedScroller_is_noop_when_no_scroller_present() {
        let container = NSView(frame: .zero)
        let textField = NSTextField(frame: .zero)
        container.addSubview(textField)

        TerminalSurfaceView.hideEmbeddedScroller(in: container)

        XCTAssertFalse(
            textField.isHidden,
            "Helper must only target NSScroller subviews, not other AppKit views."
        )
    }
}
