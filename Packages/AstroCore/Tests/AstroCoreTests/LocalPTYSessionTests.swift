import XCTest
@testable import AstroCore

final class LocalPTYSessionTests: XCTestCase {

    // RED 1 — Spawning `/bin/echo hello` produces a chunk in the output stream
    // whose UTF-8 decoded text contains "hello".
    func test_spawning_echo_yields_output_containing_hello() async throws {
        try await withSession(.init(command: "/bin/echo", arguments: ["hello"])) { session in
            let stream = session.output

            let received = Task { () -> Data in
                var collected = Data()
                for await chunk in stream {
                    collected.append(chunk)
                }
                return collected
            }

            let data = try await waitForFirst(received, timeoutSeconds: 3.0)
            let text = String(data: data, encoding: .utf8) ?? ""
            XCTAssertTrue(text.contains("hello"),
                          "Expected output to contain 'hello'; got: \(text.debugDescription)")
        }
    }

    // RED 2 — Writing "ping\n" to /bin/cat causes the output stream to emit
    // bytes whose decoded text contains "ping".
    func test_writing_to_cat_yields_echoed_output() async throws {
        try await withSession(.init(command: "/bin/cat")) { session in
            let stream = session.output

            let received = Task { () -> Data in
                var collected = Data()
                for await chunk in stream {
                    collected.append(chunk)
                    if String(data: collected, encoding: .utf8)?.contains("ping") == true {
                        return collected
                    }
                }
                return collected
            }

            try await session.write(Data("ping\n".utf8))

            let data = try await waitForFirst(received, timeoutSeconds: 3.0)
            let text = String(data: data, encoding: .utf8) ?? ""
            XCTAssertTrue(text.contains("ping"),
                          "Expected cat to echo 'ping'; got: \(text.debugDescription)")
        }
    }

    // RED 3 — `resize(cols:rows:)` is callable on a live session and does not throw.
    func test_resize_does_not_throw_on_live_session() async throws {
        try await withSession(.init(command: "/bin/cat")) { session in
            try await session.resize(cols: 120, rows: 40)
            try await session.resize(cols: 80, rows: 24)
        }
    }

    // cr-01 — Continuation captured without force-unwrap; init must not trap.
    // The AsyncStream initialiser guarantees its closure runs synchronously, so
    // the continuation is always non-nil before we use it.  This test verifies
    // that a session can be created, written to, and terminated cleanly — a
    // sequence that requires the continuation to be captured correctly.
    func test_init_captures_continuation_without_trapping() async throws {
        let session = try LocalPTYSession(options: .init(command: "/bin/cat"))
        let stream = session.output

        // Start collecting output asynchronously.
        let received = Task { () -> Data in
            var buf = Data()
            for await chunk in stream {
                buf.append(chunk)
                if String(data: buf, encoding: .utf8)?.contains("poke") == true {
                    return buf
                }
            }
            return buf
        }

        // Write something so we can confirm the stream is live.
        try await session.write(Data("poke\n".utf8))

        let data = try await waitForFirst(received, timeoutSeconds: 3.0)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("poke"),
                      "Continuation must be captured non-nil; got: \(text.debugDescription)")
        await session.terminate()
    }

    // cr-03 — When the child process exits naturally (no explicit terminate()),
    // the output stream must close (for-await loop must exit) within 2 seconds.
    // Verifies that the terminationHandler hops onto actor isolation before
    // calling continuation.finish() and _markExited(), so actor-owned state is
    // not mutated from an arbitrary GCD thread.
    func test_natural_exit_closes_output_stream() async throws {
        let session = try LocalPTYSession(options: .init(command: "/bin/echo", arguments: ["hello"]))
        let stream = session.output

        let drained = Task { () -> Bool in
            for await _ in stream {}  // drain until stream finishes
            return true
        }

        // Do NOT call terminate() — let /bin/echo exit on its own.
        // The for-await should complete within 2 seconds of process exit
        // (matches the budget used by test_terminate_closes_output_stream).
        let exited = try await waitForFirst(drained, timeoutSeconds: 2.0)
        XCTAssertTrue(exited, "Output stream should close automatically when child exits naturally.")
    }

    // RED 4 — `terminate()` causes a consumer's `for await chunk in stream` loop to exit.
    func test_terminate_closes_output_stream() async throws {
        let session = try LocalPTYSession(options: .init(command: "/bin/cat"))
        let stream = session.output

        let drained = Task { () -> Bool in
            for await _ in stream {} // drain to completion
            return true
        }

        await session.terminate()

        let exited = try await waitForFirst(drained, timeoutSeconds: 2.0)
        XCTAssertTrue(exited, "Stream should finish so `for await` exits.")
    }
}

// MARK: - Test helper

/// Runs `body` against a `LocalPTYSession` and **always** terminates it,
/// even if `body` throws (e.g. timeout). This prevents child-process leaks
/// from hanging the XCTest runner when a regressed implementation makes a
/// test time out.
private func withSession(
    _ options: PTYSpawnOptions,
    _ body: (LocalPTYSession) async throws -> Void
) async throws {
    let session = try LocalPTYSession(options: options)
    do {
        try await body(session)
        await session.terminate()
    } catch {
        await session.terminate()
        throw error
    }
}
