import Foundation
import Darwin

/// Concrete `PTYSessionService` backed by a real BSD pseudoterminal pair
/// (`openpty(3)`) and a `Foundation.Process` child.
///
/// AstroCore does **not** import SwiftTerm; the rendering side (Task 09a)
/// consumes this session's `output` stream and forwards user input via
/// `write(_:)`. See [development.md §7](../../../../../docs/development.md#7-pty-and-swiftterm).
public actor LocalPTYSession: PTYSessionService {

    public enum SessionError: Error, Sendable {
        case openptyFailed(errno: Int32)
        case spawnFailed(underlying: Error)
        case terminated
    }

    private let masterFD: Int32
    private let process: Process
    private let masterHandle: FileHandle
    nonisolated private let stream: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private var hasTerminated = false
    /// Continuations suspended in `waitForExit()`. Resumed when `_markExited()`
    /// fires (via `process.terminationHandler` or explicit `terminate()`).
    private var exitWaiters: [CheckedContinuation<Void, Never>] = []

    public init(options: PTYSpawnOptions) throws {
        // 1. Open a pty pair. openpty(3) returns master/slave fds.
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        let openResult = Darwin.openpty(&masterFD, &slaveFD, nil, nil, nil)
        guard openResult == 0 else {
            throw SessionError.openptyFailed(errno: Darwin.errno)
        }
        self.masterFD = masterFD

        // 2. Apply initial window size to the master so the child sees it.
        var winsize = Darwin.winsize(
            ws_row: options.initialRows,
            ws_col: options.initialColumns,
            ws_xpixel: 0,
            ws_ypixel: 0
        )
        _ = Darwin.ioctl(masterFD, UInt(TIOCSWINSZ), &winsize)

        // 3. Wire the slave fd into the child as stdin/stdout/stderr via FileHandle.
        //    Foundation.Process will dup these for the child on launch.
        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: options.command)
        process.arguments = options.arguments
        if let cwd = options.workingDirectory { process.currentDirectoryURL = cwd }
        if !options.environment.isEmpty { process.environment = options.environment }
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle
        self.process = process

        // 4. AsyncStream for output bytes.
        // AsyncStream's initialiser calls its closure synchronously before returning,
        // so `captured` is guaranteed to be non-nil immediately after the assignment.
        // Using an explicit optional + guard makes the contract visible and produces
        // a meaningful diagnostic if the invariant is ever violated.
        var captured: AsyncStream<Data>.Continuation?
        self.stream = AsyncStream<Data> { c in captured = c }
        guard let captured else {
            preconditionFailure("AsyncStream did not call its initializer closure")
        }
        self.continuation = captured

        // 5. Master-side FileHandle reads bytes asynchronously and yields them.
        let masterHandle = FileHandle(fileDescriptor: masterFD, closeOnDealloc: false)
        self.masterHandle = masterHandle
        masterHandle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                captured.finish()
            } else {
                captured.yield(data)
            }
        }

        // 6. Wire termination so the stream closes when the child exits.
        //    Capture `self` weakly and ferry all actor-state mutation through a
        //    Task so it runs under actor isolation. `masterHandle.readabilityHandler`,
        //    `continuation`, and `_markExited()` are all actor-owned and must not
        //    be touched from the arbitrary GCD thread that Foundation uses for
        //    terminationHandler callbacks.
        //
        //    If `self` has already been deallocated when the child exits, we do
        //    a best-effort cleanup directly on the GCD thread (no actor state
        //    to mutate; `masterHandle` and `captured` were captured by value).
        process.terminationHandler = { [weak self] _ in
            guard let self else {
                // Best-effort cleanup if the actor was deallocated before
                // the child exited.
                masterHandle.readabilityHandler = nil
                captured.finish()
                return
            }
            Task { await self.handleNaturalExit() }
        }

        // 7. Launch.
        do {
            try process.run()
        } catch {
            captured.finish()
            Darwin.close(masterFD)
            throw SessionError.spawnFailed(underlying: error)
        }
    }

    public nonisolated var output: AsyncStream<Data> { stream }

    public func write(_ data: Data) async throws {
        guard !hasTerminated else { throw SessionError.terminated }
        try masterHandle.write(contentsOf: data)
    }

    public func resize(cols: UInt16, rows: UInt16) async throws {
        guard !hasTerminated else { throw SessionError.terminated }
        var winsize = Darwin.winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        _ = Darwin.ioctl(masterFD, UInt(TIOCSWINSZ), &winsize)
    }

    public func terminate() async {
        guard !hasTerminated else { return }
        hasTerminated = true

        // 1. Kill the child via direct POSIX kill(2) — SIGKILL is unblockable.
        //    Foundation.Process.terminate() is unreliable when the child's stdio
        //    is a PTY slave. We do NOT call process.waitUntilExit() because that
        //    blocks the cooperative pool thread and can deadlock under Swift 6
        //    concurrency. The OS will reap the killed child asynchronously.
        if process.isRunning {
            _ = Darwin.kill(process.processIdentifier, SIGKILL)
        }

        // 2. Tear down the readability handler. Setting to nil cancels the
        //    underlying dispatch source. With the child killed, no new bytes
        //    will arrive on the master fd.
        masterHandle.readabilityHandler = nil

        // 3. Finish the stream so consumers exit their `for await` loop.
        continuation.finish()

        // 4. Close the master fd.
        Darwin.close(masterFD)

        // 5. Wake any waitForExit() callers.
        _markExited()
    }

    /// Suspends until the process has exited. Multiple callers are supported;
    /// all resume together when `_markExited` is called.
    public func waitForExit() async {
        if hasTerminated { return }
        await withCheckedContinuation { c in
            exitWaiters.append(c)
        }
    }

    /// Resume all suspended waitForExit() callers. Safe to call multiple
    /// times — the second call finds an empty waiters list. Also flips
    /// `hasTerminated` so any future waitForExit() callers return without
    /// suspending.
    private func _markExited() {
        hasTerminated = true
        let waiters = exitWaiters
        exitWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    /// Called from `process.terminationHandler` after hopping onto actor
    /// isolation. Performs the same cleanup as `terminate()` but does NOT
    /// kill the child (it's already exited) and does NOT close the master fd
    /// (`terminate()` does that; natural exit lets the deinit handle it).
    private func handleNaturalExit() {
        masterHandle.readabilityHandler = nil
        continuation.finish()
        _markExited()
    }

    deinit {
        masterHandle.readabilityHandler = nil
        Darwin.close(masterFD)
    }

    /// True if the shell process has any direct child processes (vim, an SSH
    /// session, a long-running script, etc.). Uses BSD `sysctl(KERN_PROC_PPID)`
    /// — same mechanism `ps -A -o ppid,pid` uses under the hood.
    /// Returns false if the shell has already terminated or if the query fails.
    public func hasRunningChildren() async -> Bool {
        guard !hasTerminated, process.isRunning else { return false }
        return Self.countChildren(of: process.processIdentifier) > 0
    }

    /// Count direct children of `ppid` via `sysctl(KERN_PROC, KERN_PROC_PPID, ppid)`.
    /// Returns 0 on any error (caller treats "we don't know" as "no children"
    /// so we don't spam confirmation dialogs in pathological cases).
    ///
    /// `KERN_PROC_PPID` is not exposed as a Swift constant in Darwin; the
    /// value (6) is the standard `<sys/sysctl.h>` macro for "list processes
    /// by parent pid."
    nonisolated private static func countChildren(of ppid: pid_t) -> Int {
        let KERN_PROC_PPID: Int32 = 6
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PPID, ppid]
        var size = 0
        // First call: discover required buffer size.
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0 else { return 0 }
        guard size > 0 else { return 0 }
        let count = size / MemoryLayout<kinfo_proc>.stride
        return count
    }
}
