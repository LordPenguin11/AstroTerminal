/// A domain-level error thrown from a slash-command handler.
///
/// The engine catches only `CommandExecutionError` and converts it to
/// `.failure(error.failureDescription)`.  Any other `Error` (programming
/// errors, force-unwrap traps, unexpected nil coercions) propagates as a
/// thrown error so callers — and crash reporters — see it.
public protocol CommandExecutionError: Error {
    /// Human-readable message shown in the command result failure output.
    var failureDescription: String { get }
}
