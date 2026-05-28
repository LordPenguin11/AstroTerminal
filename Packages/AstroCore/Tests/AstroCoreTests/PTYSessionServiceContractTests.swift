import XCTest
@testable import AstroCore

final class PTYSessionServiceContractTests: XCTestCase {

    // RED 1 — A subscriber to `output` receives bytes yielded by the session.
    func test_subscriber_receives_bytes_yielded_into_output_stream() async throws {
        let session = StubPTYSession()
        let stream = session.output

        let received = Task { () -> Data? in
            for await chunk in stream { return chunk }
            return nil
        }

        await session.emit(Data("hello".utf8))

        let chunk = try await waitForFirst(received, timeoutSeconds: 1.0)
        XCTAssertEqual(chunk, Data("hello".utf8))
    }

    // RED 2 — Bytes passed to `write(_:)` are recorded on the conformer.
    func test_write_records_bytes_on_session() async throws {
        let session = StubPTYSession()

        try await session.write(Data("ping\n".utf8))
        try await session.write(Data("pong\n".utf8))

        let written = await session.writtenData
        XCTAssertEqual(written, [Data("ping\n".utf8), Data("pong\n".utf8)])
    }

    // RED 3a — `resize(cols:rows:)` is callable without throwing on a live session.
    func test_resize_does_not_throw_on_live_session() async throws {
        let session = StubPTYSession()
        try await session.resize(cols: 120, rows: 40)
        let size = await session.lastSize
        XCTAssertEqual(size?.cols, 120)
        XCTAssertEqual(size?.rows, 40)
    }

    // RED 3b — `terminate()` closes the output stream so consumers exit `for await`.
    func test_terminate_closes_output_stream() async throws {
        let session = StubPTYSession()
        let stream = session.output

        let drained = Task { () -> Int in
            var count = 0
            for await _ in stream { count += 1 }
            return count
        }

        await session.emit(Data("a".utf8))
        await session.emit(Data("b".utf8))
        await session.terminate()

        let count = try await waitForFirst(drained, timeoutSeconds: 1.0)
        XCTAssertEqual(count, 2, "Stream should yield both emitted chunks and then finish after terminate.")
    }
}

// MARK: - Helpers

/// Awaits a `Task`'s value with a timeout. Throws on timeout so a hung test fails fast.
func waitForFirst<T: Sendable>(_ task: Task<T, Never>, timeoutSeconds: Double) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { await task.value }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            throw TestTimeout()
        }
        let result = try await group.next()!
        group.cancelAll()
        return result
    }
}

struct TestTimeout: Error {}
