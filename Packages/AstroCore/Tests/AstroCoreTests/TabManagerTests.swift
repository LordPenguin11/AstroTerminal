import XCTest
@testable import AstroCore

/// Actor-isolated capture of the most recent PTYSpawnOptions a factory was
/// invoked with. Used by B-shell tests that inspect default launch args.
private actor OptionsCapture {
    var value: PTYSpawnOptions?
    func set(_ opts: PTYSpawnOptions) { value = opts }
}

@MainActor
final class TabManagerTests: XCTestCase {

    // RED 5 — `createTab(cwd:)` returns a TabSession with a fresh UUID + the given cwd,
    // and publishes exactly one `TabCreated` event whose id matches the session's id.
    func test_createTab_publishes_TabCreated_with_matching_id() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: TabCreated.self)
        _ = await bus.subscriberCount(for: TabCreated.self) // flush registration

        let receivedEvent = Task { () -> TabCreated? in
            for await event in stream { return event }
            return nil
        }

        let cwd = URL(fileURLWithPath: "/tmp")
        let session = try await tm.createTab(cwd: cwd)

        let event = try await waitForFirst(receivedEvent, timeoutSeconds: 1.0)
        XCTAssertNotNil(event, "Expected TabCreated event to be published.")
        XCTAssertEqual(event?.id, session.id, "TabCreated.id must match the new TabSession's id.")
        XCTAssertEqual(session.workingDirectory, cwd)
    }

    // RED 7 — `selectTab(id:)` updates `activeTab` to point at the given session
    // and publishes `ActiveTabChanged` with the new id.
    func test_selectTab_updates_activeTab_and_publishes_event() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: ActiveTabChanged.self)
        _ = await bus.subscriberCount(for: ActiveTabChanged.self)
        let receivedEvent = Task { () -> ActiveTabChanged? in
            for await event in stream { return event }
            return nil
        }

        _ = try await tm.createTab(cwd: nil)
        let second = try await tm.createTab(cwd: nil)

        tm.selectTab(id: second.id)

        XCTAssertEqual(tm.activeTab?.id, second.id)

        let event = try await waitForFirst(receivedEvent, timeoutSeconds: 1.0)
        XCTAssertEqual(event?.id, second.id)
    }

    // RED 8 — `writeInput(tabId:data:)` forwards bytes to the PTY session
    // matching `tabId`, and not to any other session.
    func test_writeInput_forwards_bytes_to_only_the_matching_session() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })

        let first = try await tm.createTab(cwd: nil)
        let second = try await tm.createTab(cwd: nil)
        let firstStub = try XCTUnwrap(tm.pty(for: first.id) as? StubPTYSession)
        let secondStub = try XCTUnwrap(tm.pty(for: second.id) as? StubPTYSession)

        try await tm.writeInput(tabId: second.id, data: Data("xyz".utf8))

        let firstWritten = await firstStub.writtenData
        let secondWritten = await secondStub.writtenData
        XCTAssertEqual(firstWritten, [], "First session should not have received any bytes.")
        XCTAssertEqual(secondWritten, [Data("xyz".utf8)], "Second session should have received the input.")
    }

    // RED 9 — `closeTab(id:)` with an unknown id throws `TabManagerError.unknownTab`.
    func test_closeTab_unknown_id_throws() async {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let unknownId = UUID()

        do {
            try await tm.closeTab(id: unknownId)
            XCTFail("Expected closeTab to throw for an unknown id.")
        } catch let error as TabManagerError {
            XCTAssertEqual(error, .unknownTab(id: unknownId))
        } catch {
            XCTFail("Expected TabManagerError.unknownTab; got \(error)")
        }
    }

    // RED 6 — `closeTab(id:)` terminates the underlying PTY session
    // (asserted via the stub's `terminated` flag) and publishes `TabClosed`.
    func test_closeTab_terminates_session_and_publishes_TabClosed() async throws {
        let bus = EventBus()
        let stubFactory: PTYSessionFactory = { _ in StubPTYSession() }
        let tm = TabManager(eventBus: bus, sessionFactory: stubFactory)

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: TabClosed.self)
        _ = await bus.subscriberCount(for: TabClosed.self)
        let receivedEvent = Task { () -> TabClosed? in
            for await event in stream { return event }
            return nil
        }

        let session = try await tm.createTab(cwd: nil)
        let stub = try XCTUnwrap(tm.pty(for: session.id) as? StubPTYSession)

        try await tm.closeTab(id: session.id)

        let event = try await waitForFirst(receivedEvent, timeoutSeconds: 1.0)
        XCTAssertEqual(event?.id, session.id)
        let isTerminated = await stub.hasTerminated
        XCTAssertTrue(isTerminated, "PTY session for the closed tab must have been terminated.")
        XCTAssertNil(tm.tabs.first(where: { $0.id == session.id }), "Closed tab must be removed from `tabs`.")
    }

    // Cycle B5a — `setTitle(for:_:)` updates the stored TabSession's title
    // and publishes `TabTitleChanged(id:title:)`. Needed so the terminal
    // delegate can react to OSC 0/2 (`setTerminalTitle` callbacks from vim,
    // tmux, etc.) and update the tab bar.
    func test_setTitle_updates_TabSession_title_and_publishes_TabTitleChanged() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: nil)

        // FIXME(cr-24): migrate to subscribe(_:)
        let stream = await bus.stream(of: TabTitleChanged.self)
        _ = await bus.subscriberCount(for: TabTitleChanged.self)
        let received = Task { () -> TabTitleChanged? in
            for await event in stream { return event }
            return nil
        }

        tm.setTitle(for: session.id, "vim — file.swift")

        XCTAssertEqual(tm.tabs.first(where: { $0.id == session.id })?.title,
                       "vim — file.swift",
                       "TabSession.title must be updated to the new value")

        let event = try await waitForFirst(received, timeoutSeconds: 1.0)
        XCTAssertEqual(event?.id, session.id)
        XCTAssertEqual(event?.title, "vim — file.swift")
    }

    // Cycle B5a — `setTitle(for:_:)` is a no-op for unknown ids (does not
    // throw, does not publish). Mirrors `selectTab(id:)`'s guard pattern.
    func test_setTitle_for_unknown_id_is_noop() async {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        // No tabs created. Call setTitle with a random id — must not crash.
        tm.setTitle(for: UUID(), "ignored")
        XCTAssertTrue(tm.tabs.isEmpty)
    }

    // Cycle B6 — `setWorkingDirectory(for:_:)` updates the stored TabSession's
    // workingDirectory. Used by the terminal delegate when the shell emits
    // OSC 7 (current-directory) sequences. Note: no event is published for
    // cwd alone — the delegate that calls this also publishes
    // `TabTitleChanged` with the new cwd basename, so the tab bar refreshes.
    func test_setWorkingDirectory_updates_TabSession_workingDirectory() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: nil)

        let target = URL(fileURLWithPath: "/Users/longvo/Work")
        tm.setWorkingDirectory(for: session.id, target)

        XCTAssertEqual(tm.tabs.first(where: { $0.id == session.id })?.workingDirectory,
                       target,
                       "TabSession.workingDirectory must be updated to the new value")
    }

    // Cycle 3f — when a PTY's process exits naturally (user types `exit`),
    // TabManager must auto-close the corresponding tab so the user doesn't
    // see a zombie session. Detected via `PTYSessionService.waitForExit()`.
    func test_tabManager_auto_closes_tab_when_PTY_exits() async throws {
        let bus = EventBus()
        let stub = StubPTYSession()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in stub })
        let session = try await tm.createTab(cwd: nil)
        _ = try await tm.createTab(cwd: nil) // keep one tab alive so we don't auto-spawn

        XCTAssertEqual(tm.tabs.count, 2)

        // Simulate the shell exiting (user typed `exit`).
        await stub.terminate()

        // Give the watcher Task time to react.
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertNil(tm.tabs.first(where: { $0.id == session.id }),
                     "Tab whose PTY exited must be auto-closed")
    }

    // Cycle 3f — if the user closes the LAST tab (or its PTY exits),
    // TabManager auto-spawns a fresh tab so the window doesn't go empty.
    // Auto-spawn defaults match `ensureInitialTab` / createTab(cwd: nil).
    func test_tabManager_spawns_new_tab_when_last_PTY_exits() async throws {
        let bus = EventBus()
        let stub = StubPTYSession()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in
            // Each call returns a FRESH stub so we don't reuse the dead one.
            StubPTYSession()
        })
        let session = try await tm.createTab(cwd: nil)
        XCTAssertEqual(tm.tabs.count, 1)
        _ = session

        // Pretend the only PTY exited. (We hand-terminate the captured stub
        // via session(for:) since the factory returned a different one. Hack
        // for test cleanliness: just use the factory's first dispense.)
        let actualPTY = tm.session(for: session.id) as? StubPTYSession
        await actualPTY?.terminate()

        // Give the watcher Task time to react: close the dead tab AND
        // create a replacement.
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(tm.tabs.count, 1,
                       "After last tab's PTY exits, TabManager must spawn a replacement tab")
        XCTAssertNotEqual(tm.tabs.first?.id, session.id,
                          "Replacement tab must be a NEW tab, not the old one")
    }

    // Cycle 3a-C1 — `PTYSessionService` exposes whether the session has any
    // running child processes (so the UI can prompt for confirmation before
    // closing a tab that has vim, an SSH session, etc.).
    // The stub returns false in tests; real impl uses libproc/sysctl.
    func test_PTYSessionService_hasRunningChildren_defaults_to_false_on_stub() async {
        let stub = StubPTYSession()
        let hasChildren = await stub.hasRunningChildren()
        XCTAssertFalse(hasChildren,
                       "StubPTYSession must default to no children — tests should never accidentally trigger confirmation")
    }

    // Cycle B-shell — `createTab` must spawn the shell as a **login shell**
    // (arguments include "-l") so .zprofile and friends are sourced. Without
    // this, the shell can't find user tools like rbenv / starship, and many
    // .zshrc setups have a line-1 redirect like `[[ -o login ]] || exec ~/.zshrc`
    // that fails with "permission denied" because .zshrc isn't chmod +x.
    func test_createTab_spawns_shell_as_login_shell() async throws {
        let bus = EventBus()
        let captured = OptionsCapture()
        let tm = TabManager(eventBus: bus) { opts in
            await captured.set(opts)
            return StubPTYSession()
        }
        _ = try await tm.createTab(cwd: nil)
        let opts = await captured.value
        XCTAssertEqual(opts?.arguments, ["-l"],
                       "Shell should be launched with -l so .zprofile is sourced (matches Terminal.app / iTerm2 default)")
    }

    // Cycle B-shell — `createTab(cwd: nil)` defaults to the user's home
    // directory, not the parent process's cwd (which is wherever Xcode
    // launched from — typically `/`). Matches Terminal.app default.
    func test_createTab_defaults_workingDirectory_to_user_home() async throws {
        let bus = EventBus()
        let captured = OptionsCapture()
        let tm = TabManager(eventBus: bus) { opts in
            await captured.set(opts)
            return StubPTYSession()
        }
        _ = try await tm.createTab(cwd: nil)
        let opts = await captured.value
        XCTAssertEqual(opts?.workingDirectory,
                       FileManager.default.homeDirectoryForCurrentUser,
                       "Default cwd must be user home, not nil (which inherits from parent process)")
    }

    // Cycle B-shell — `createTab` sets `TERM=xterm-256color` so programs
    // detect 256-color support (vim, htop, etc.). SwiftTerm impersonates
    // xterm; without this var, programs default to ancient terminal types.
    func test_createTab_sets_TERM_environment_variable() async throws {
        let bus = EventBus()
        let captured = OptionsCapture()
        let tm = TabManager(eventBus: bus) { opts in
            await captured.set(opts)
            return StubPTYSession()
        }
        _ = try await tm.createTab(cwd: nil)
        let opts = await captured.value
        XCTAssertEqual(opts?.environment["TERM"], "xterm-256color",
                       "TERM should be xterm-256color so programs use the full color palette")
    }

    // cr-07 — selectNextTab advances active tab by one, wraps, and is a no-op
    // when there is only one tab or no active tab.

    func test_selectNextTab_advances_active() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let a = try await tm.createTab(cwd: nil)
        let b = try await tm.createTab(cwd: nil)
        _ = try await tm.createTab(cwd: nil) // C — unused directly
        tm.selectTab(id: a.id)

        tm.selectNextTab()

        XCTAssertEqual(tm.activeTabId, b.id,
                       "selectNextTab from A (index 0) must make B (index 1) active")
    }

    func test_selectNextTab_wraps_at_end() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let a = try await tm.createTab(cwd: nil)
        _ = try await tm.createTab(cwd: nil) // B
        let c = try await tm.createTab(cwd: nil)
        tm.selectTab(id: c.id)

        tm.selectNextTab()

        XCTAssertEqual(tm.activeTabId, a.id,
                       "selectNextTab from C (last index) must wrap to A (index 0)")
    }

    func test_selectNextTab_with_one_tab_is_noop() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let a = try await tm.createTab(cwd: nil)
        tm.selectTab(id: a.id)

        tm.selectNextTab()

        XCTAssertEqual(tm.activeTabId, a.id,
                       "selectNextTab with a single tab must leave activeTabId unchanged")
    }

    func test_selectNextTab_with_no_active_tab_is_noop() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        _ = try await tm.createTab(cwd: nil)
        // Deliberately leave activeTabId as whatever it is after createTab.
        // We want nil — force it by not calling selectTab and relying on the
        // fact that createTab does NOT call selectTab itself.
        // Verify assumption first, then test the no-op.
        // (If activeTabId is non-nil here we still test the no-op contract:
        //  with two separate tabs we can fabricate a nil scenario by testing
        //  on a fresh manager with NO tabs created yet.)
        let bus2 = EventBus()
        let tm2 = TabManager(eventBus: bus2, sessionFactory: { _ in StubPTYSession() })
        _ = try await tm2.createTab(cwd: nil)
        // activeTabId starts nil because createTab never calls selectTab.
        XCTAssertNil(tm2.activeTabId, "Precondition: activeTabId must be nil before any selectTab call")

        tm2.selectNextTab()

        XCTAssertNil(tm2.activeTabId,
                     "selectNextTab when activeTabId is nil must remain nil")
    }

    func test_selectPreviousTab_wraps_at_start() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let a = try await tm.createTab(cwd: nil)
        _ = try await tm.createTab(cwd: nil) // B
        let c = try await tm.createTab(cwd: nil)
        tm.selectTab(id: a.id)

        tm.selectPreviousTab()

        XCTAssertEqual(tm.activeTabId, c.id,
                       "selectPreviousTab from A (index 0) must wrap to C (last index)")
    }

    // Cycle B6 — nil clears the working directory.
    func test_setWorkingDirectory_with_nil_clears_the_field() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: URL(fileURLWithPath: "/tmp"))

        tm.setWorkingDirectory(for: session.id, nil)

        XCTAssertNil(tm.tabs.first(where: { $0.id == session.id })?.workingDirectory,
                     "Passing nil to setWorkingDirectory must clear the field")
    }
}
