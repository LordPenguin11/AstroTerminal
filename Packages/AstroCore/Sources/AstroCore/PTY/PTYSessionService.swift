import Foundation

/// One PTY-backed shell session.
///
/// A *session* is the running process plus its byte streams. The application
/// holds many of these (one per tab) via `TabManager`. Conformers are
/// expected to be reference-types isolated as actors so byte writes from
/// background work are race-free.
///
/// See:
/// - [development.md §7](../../../../../docs/development.md#7-pty-and-swiftterm)
/// - [spec §8](../../../../../docs/superpowers/specs/2026-05-26-astro-terminal-design.md#8-terminal-implementation-notes)
public protocol PTYSessionService: Sendable, AnyObject {
    /// Process output as it arrives. The stream finishes when the session
    /// terminates (process exit or explicit `terminate()`).
    nonisolated var output: AsyncStream<Data> { get }

    /// Send bytes into the session (typically keyboard input).
    func write(_ data: Data) async throws

    /// Inform the PTY of a new window size in cells.
    func resize(cols: UInt16, rows: UInt16) async throws

    /// Stop the process and finish the output stream so consumers exit
    /// their `for await` loop.
    func terminate() async

    /// True if the session's process has at least one running child (i.e. the
    /// user has launched a foreground program like vim, an SSH session, a
    /// long-running script, etc.). Used by the UI to confirm before closing
    /// a tab so the user doesn't lose work to an accidental ⌘W.
    /// Stubs return false; production reads via `sysctl(KERN_PROC_PPID)`.
    func hasRunningChildren() async -> Bool

    /// Suspends until the session's process has exited (naturally, e.g. the
    /// user typed `exit`, OR via explicit `terminate()`). Multiple callers
    /// may await concurrently; all resume together when exit happens.
    /// Returns immediately if the process has already exited.
    /// Used by `TabManager` to auto-close tabs whose PTY died.
    func waitForExit() async
}
