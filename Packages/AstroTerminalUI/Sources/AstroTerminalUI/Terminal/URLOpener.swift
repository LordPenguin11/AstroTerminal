import AppKit

/// Opens a URL via some system mechanism (default: `NSWorkspace.shared.open`).
/// Injected into `TerminalSurfaceView.Coordinator` so the URL-open behavior is
/// testable without hitting the real macOS workspace.
@MainActor
protocol URLOpener {
    func open(_ url: URL)
}

/// Production opener: routes to `NSWorkspace.shared.open(_:)` so the URL
/// opens in the user's default browser (or whatever app claims the scheme).
struct SystemURLOpener: URLOpener {
    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

/// A value-type allowlist of URL schemes that may be opened.
///
/// `URLSchemeAllowlist` is `Sendable` and has no UI/AppKit dependency so it
/// can be freely shared across actor boundaries and used in tests without
/// `@MainActor`.
struct URLSchemeAllowlist: Sendable {
    /// The set of lower-cased scheme strings that are permitted.
    let allowed: Set<String>

    /// Creates an allowlist from the provided scheme strings.
    /// All strings are lowercased at init time so that callers passing
    /// `["HTTP", "HTTPS"]` get a gate that actually opens those URLs.
    init(allowed: some Sequence<String>) {
        self.allowed = Set(allowed.map { $0.lowercased() })
    }

    /// Default allowlist: only `http` and `https` are permitted. This blocks
    /// `file://`, `ssh://`, `javascript:`, and any other scheme that could be
    /// injected via hostile OSC 8 sequences in the terminal.
    static let `default` = URLSchemeAllowlist(allowed: ["http", "https"])

    /// Returns `true` when `url`'s scheme is in `allowed`.
    /// Returns `false` when the URL has no scheme at all.
    func permits(_ url: URL) -> Bool {
        guard let scheme = url.scheme else { return false }
        return allowed.contains(scheme.lowercased())
    }
}

/// A `URLOpener` decorator that checks `allowlist.permits(_:)` before
/// forwarding to `base`. URLs whose scheme is absent or not in the allowlist
/// are silently dropped — no error is surfaced to the caller because the
/// terminal delegate call-site has no recovery path.
@MainActor
struct GatedURLOpener: URLOpener {
    let allowlist: URLSchemeAllowlist
    let base: any URLOpener

    init(allowlist: URLSchemeAllowlist = .default, base: any URLOpener) {
        self.allowlist = allowlist
        self.base = base
    }

    func open(_ url: URL) {
        guard allowlist.permits(url) else { return }
        base.open(url)
    }
}
