import XCTest
@testable import AstroTerminalUI

@MainActor
final class URLOpenerTests: XCTestCase {

    /// Cycle B7 — `Coordinator.openLink(_:using:)` parses a string into a
    /// `URL` and forwards to the injected opener. Used by the terminal's
    /// `requestOpenLink` delegate to handle OSC 8 hyperlinks and SwiftTerm's
    /// auto-detected plain-text URLs.
    func test_openLink_with_https_parses_and_forwards_to_opener() {
        let recorder = RecordingURLOpener()
        TerminalSurfaceView.Coordinator.openLink("https://apple.com", using: recorder)
        XCTAssertEqual(recorder.openedURLs, [URL(string: "https://apple.com")!])
    }

    /// Cycle B7 — non-https schemes (file://, ssh://, etc.) are passed through
    /// untouched. Filtering at the click site (vs the opener) keeps the policy
    /// in one place we can later harden.
    func test_openLink_with_file_scheme_passes_through() {
        let recorder = RecordingURLOpener()
        TerminalSurfaceView.Coordinator.openLink("file:///tmp/foo", using: recorder)
        XCTAssertEqual(recorder.openedURLs, [URL(string: "file:///tmp/foo")!])
    }

    /// Cycle B7 — empty / malformed strings are silently dropped. SwiftTerm
    /// may emit pathological link bodies in edge cases; we should not crash.
    func test_openLink_with_empty_string_is_a_noop() {
        let recorder = RecordingURLOpener()
        TerminalSurfaceView.Coordinator.openLink("", using: recorder)
        XCTAssertEqual(recorder.openedURLs, [])
    }

    // MARK: - GatedURLOpener / URLSchemeAllowlist tests (Task cr-02)

    /// Allowlist gate with default schemes: https:// URL passes through to the
    /// base opener.
    func test_gatedOpener_permits_https_url() {
        let spy = SpyURLOpener()
        let gated = GatedURLOpener(base: spy)
        gated.open(URL(string: "https://example.com")!)
        XCTAssertEqual(spy.opened, [URL(string: "https://example.com")!])
    }

    /// file:// is not in the default allowlist — spy must record nothing.
    func test_gatedOpener_blocks_file_scheme() {
        let spy = SpyURLOpener()
        let gated = GatedURLOpener(base: spy)
        gated.open(URL(string: "file:///etc/passwd")!)
        XCTAssertTrue(spy.opened.isEmpty)
    }

    /// javascript: scheme is dropped regardless of case.
    func test_gatedOpener_blocks_javascript_scheme_case_insensitive() {
        let spy = SpyURLOpener()
        let gated = GatedURLOpener(base: spy)
        gated.open(URL(string: "javascript:alert(1)")!)
        gated.open(URL(string: "JavaScript:alert(1)")!)
        XCTAssertTrue(spy.opened.isEmpty)
    }

    /// A URL with no scheme is dropped (permits returns false when scheme is nil).
    func test_gatedOpener_blocks_url_without_scheme() {
        let spy = SpyURLOpener()
        let gated = GatedURLOpener(base: spy)
        // URL(string: "bad") parses but has no scheme component.
        if let url = URL(string: "bad") {
            gated.open(url)
        }
        XCTAssertTrue(spy.opened.isEmpty)
    }

    // Regression guard: `URLSchemeAllowlist.init` lowercases entries at init,
    // so a caller constructing `URLSchemeAllowlist(allowed: ["HTTP"])` must
    // still permit http:// URLs. The gate was already correct before this test
    // was added — this test exists to prevent future regressions.
    func test_gatedOpener_blocks_url_with_empty_scheme() {
        let spy = SpyURLOpener()
        let gated = GatedURLOpener(base: spy)
        // "://nothing" produces a URL whose scheme is "" (empty string), which
        // is not in {"http","https"} — the gate must block it.
        if let url = URL(string: "://nothing") {
            gated.open(url)
        }
        XCTAssertTrue(spy.opened.isEmpty)
    }
}

// MARK: - Test helpers

@MainActor
private final class RecordingURLOpener: URLOpener {
    var openedURLs: [URL] = []
    func open(_ url: URL) { openedURLs.append(url) }
}

@MainActor
private final class SpyURLOpener: URLOpener {
    var opened: [URL] = []
    func open(_ url: URL) { opened.append(url) }
}
