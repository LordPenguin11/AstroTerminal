import XCTest
@testable import AstroTerminalUI

final class TabBarA11yTests: XCTestCase {

    func test_select_label_includes_tab_title() {
        XCTAssertEqual(TabBarA11y.select("zsh"), "Select tab zsh")
    }

    func test_close_label_includes_tab_title() {
        XCTAssertEqual(TabBarA11y.close("zsh"), "Close zsh")
    }

    func test_new_tab_label_is_stable() {
        XCTAssertEqual(TabBarA11y.newTab, "New tab")
    }
}
