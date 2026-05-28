import XCTest
@testable import AstroCore
import AstroKit
@testable import AstroTerminalUI

@MainActor
final class MenuActionsTests: XCTestCase {

    // RED — createTab failure publishes TerminalIOFailed on the bus.
    //
    // Build an AppEnvironment whose TabManager factory always throws
    // LocalPTYSession.SessionError.spawnFailed. Subscribe to TerminalIOFailed
    // before calling MenuActions.createTab(in:). Await the event; assert it
    // has kind == .write (closest semantic to a spawn/tab-creation failure).
    func test_menu_create_tab_publishes_event_on_failure() async throws {
        // Arrange: environment whose factory always throws spawnFailed.
        struct SpawnError: Error {}
        let spawnError = SpawnError()

        let events = EventBus()
        let tabManager = TabManager(eventBus: events) { _ in
            throw spawnError
        }
        let env = AppEnvironment(
            config: ConfigService(),
            events: events,
            tabManager: tabManager,
            registry: DefaultFeatureRegistry(),
            engine: QuickCommandEngine()
        )

        // Subscribe BEFORE triggering the failure so we don't miss the event.
        let stream = await events.stream(of: TerminalIOFailed.self)
        // Flush bus actor mailbox to ensure subscription is registered.
        _ = await events.subscriberCount(for: TerminalIOFailed.self)

        // Act: createTab — factory throws, MenuActions must catch and publish.
        await MenuActions.createTab(in: env)

        // Assert: collect the first event within 500ms.
        let collectTask = Task<TerminalIOFailed?, Never> {
            for await e in stream { return e }
            return nil
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        let event = await collectTask.value
        collectTask.cancel()

        XCTAssertNotNil(event, "createTab failure must publish TerminalIOFailed on the event bus")
        XCTAssertEqual(event?.kind, .write, "event kind must be .write for a createTab failure")
    }
}
