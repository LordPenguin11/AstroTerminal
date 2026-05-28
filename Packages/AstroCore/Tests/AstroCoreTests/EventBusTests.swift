import XCTest
@testable import AstroCore

final class EventBusTests: XCTestCase {

    // MARK: - Cycle 1: subscriber receives one published event of its subscribed type

    func test_subscriber_receives_published_event_of_subscribed_type() async {
        let bus = EventBus()
        let expectedID = UUID()

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: TabCreated.self)
        _ = await bus.subscriberCount(for: TabCreated.self) // warm-up: wait for unstructured Task to register
        let received = Task { await stream.first(where: { _ in true }) }

        await bus.publish(TabCreated(id: expectedID))

        let event = await received.value
        XCTAssertEqual(event?.id, expectedID)
    }

    // MARK: - Cycle 2: subscribing to type A does not receive events of type B

    func test_subscriber_does_not_receive_events_of_different_type() async {
        let bus = EventBus()

        // FIXME(cr-24): migrate to subscribe(_:)
        let tabClosedStream = await bus.stream(of: TabClosed.self)
        _ = await bus.subscriberCount(for: TabClosed.self) // warm-up: wait for unstructured Task to register

        // We want to verify that publishing TabCreated does NOT deliver anything to TabClosed stream.
        // We publish a TabCreated, then a TabClosed (with known id), and confirm only the TabClosed arrives.
        let expectedID = UUID()

        let received = Task {
            await tabClosedStream.first(where: { _ in true })
        }

        await bus.publish(TabCreated(id: UUID()))    // should NOT appear in TabClosed stream
        await bus.publish(TabClosed(id: expectedID)) // this one should appear

        let event = await received.value
        XCTAssertEqual(event?.id, expectedID)
    }

    // MARK: - Cycle 3: multiple subscribers of the same type each receive the event

    func test_multiple_subscribers_each_receive_the_same_event() async {
        let bus = EventBus()
        let expectedID = UUID()

        // FIXME(cr-24): migrate to subscribe(_:)
        let streamA = await bus.stream(of: ActiveTabChanged.self)
        let streamB = await bus.stream(of: ActiveTabChanged.self)
        _ = await bus.subscriberCount(for: ActiveTabChanged.self) // warm-up: wait for unstructured Tasks to register

        let receivedA = Task { await streamA.first(where: { _ in true }) }
        let receivedB = Task { await streamB.first(where: { _ in true }) }

        await bus.publish(ActiveTabChanged(id: expectedID))

        let eventA = await receivedA.value
        let eventB = await receivedB.value

        XCTAssertEqual(eventA?.id, expectedID)
        XCTAssertEqual(eventB?.id, expectedID)
    }

    // MARK: - Cycle 4: cancelling the consuming Task unregisters; subsequent publish does not crash

    func test_cancelling_consuming_task_unregisters_and_subsequent_publish_does_not_crash() async throws {
        let bus = EventBus()

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: ThemeChanged.self)

        // Start a consumer task that iterates the stream indefinitely.
        let consumer = Task {
            for await _ in stream { }
        }

        // Give the consumer task a moment to start iterating.
        try await Task.sleep(nanoseconds: 10_000_000) // 10 ms

        // Cancel the consumer — this should trigger onTermination → unregister.
        consumer.cancel()

        // Allow the cancellation/cleanup to propagate.
        try await Task.sleep(nanoseconds: 10_000_000) // 10 ms

        // Publishing after cancellation must not crash or deadlock.
        await bus.publish(ThemeChanged(name: "catppuccin-mocha"))
        await bus.publish(ThemeChanged(name: "nord"))

        // If we get here without crashing the test passes.
        // Optionally assert subscriber count is 0 (requires internal access):
        let count = await bus.subscriberCount(for: ThemeChanged.self)
        XCTAssertEqual(count, 0, "Cancelled subscriber should be unregistered")
    }

    // MARK: - Cycle 5 (cr-24): subscribe(_:) registers synchronously — no warm-up needed

    func test_async_subscribe_receives_events_published_immediately_after() async {
        let bus = EventBus()
        let expectedID = UUID()

        // subscribe(_:) is async — registration happens inside the actor body before it returns,
        // so there is no race window and no subscriberCount warm-up needed.
        let stream = await bus.subscribe(TabCreated.self)

        let received = Task { await stream.first(where: { _ in true }) }

        await bus.publish(TabCreated(id: expectedID))

        let event = await received.value
        XCTAssertEqual(event?.id, expectedID, "subscribe(_:) must receive the event without a warm-up barrier")
    }
}
