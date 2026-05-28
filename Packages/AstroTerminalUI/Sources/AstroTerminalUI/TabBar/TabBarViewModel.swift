import Foundation
import AstroCore

/// View-model for the tab bar.
///
/// Subscribes to `TabCreated`, `TabClosed`, and `ActiveTabChanged` events via
/// the `EventBus` and re-publishes to SwiftUI via `ObservableObject`. All
/// mutations happen on `@MainActor` because `TabManager` is `@MainActor`.
///
/// # Design choice: EventBus subscription (Option A)
///
/// Rather than reading `tabManager.tabs` directly at render time (Option B),
/// we subscribe to typed events and call `objectWillChange.send()` so SwiftUI
/// gets a clean, explicit invalidation signal. This also means the view-model
/// is the single source of truth for tab state in the UI layer.
@MainActor
public final class TabBarViewModel: ObservableObject {

    // MARK: - Observed state

    /// Ordered list of current tabs — read-through from TabManager.
    public var tabs: [TabSession] { tabManager.tabs }

    /// Currently active tab id — read-through from TabManager.
    public var activeTabId: UUID? { tabManager.activeTabId }

    // MARK: - Private

    private let tabManager: TabManager
    private let eventBus: EventBus
    // Retain the tasks so they live as long as the view-model.
    private var subscriptionTasks: [Task<Void, Never>] = []

    // MARK: - Init

    public init(tabManager: TabManager, eventBus: EventBus) {
        self.tabManager = tabManager
        self.eventBus = eventBus
        #if DEBUG
        TabBarViewModel.debugInitCount += 1
        #endif
        startSubscriptions()
    }

    deinit {
        for task in subscriptionTasks { task.cancel() }
    }

    // MARK: - DEBUG

    #if DEBUG
    /// Counts how many times `init` has fired. Useful in tests that verify a
    /// single `TabBarViewModel` is constructed for the app shell. Reset to 0
    /// at the start of each test to avoid cross-test pollution.
    public static var debugInitCount: Int = 0
    #endif

    // MARK: - Actions

    /// Selects the tab with the given id.
    public func selectTab(id: UUID) {
        tabManager.selectTab(id: id)
    }

    /// Creates a new tab AND selects it as active so the user sees + types
    /// into it immediately. Without the select, `/tab new` and ⌘T appear to do
    /// nothing from the user's perspective: the tab bar shows the new entry
    /// but focus + bytes stay in the previously-active tab.
    @discardableResult
    public func newTab() async -> TabSession? {
        guard let session = try? await tabManager.createTab(cwd: nil) else { return nil }
        tabManager.selectTab(id: session.id)
        return session
    }

    /// Closes the tab with the given id.
    /// No-op if `id` is the only remaining tab (minimum 1 tab rule).
    ///
    /// `gate` decides whether to prompt the user when the tab has a running
    /// child process (e.g. vim). Defaults to `.standard()` which shows an
    /// NSAlert in production. Tests pass a gate with a stub askUser closure.
    public func closeTab(id: UUID, gate: TabCloseGate = .standard()) async {
        guard tabManager.tabs.count > 1 else { return }
        guard await gate.canClose(tabId: id, in: tabManager) else { return }
        try? await tabManager.closeTab(id: id)
    }

    /// Advances to the next tab, cycling back to the first if at the end.
    public func selectNextTab() {
        let tabs = tabManager.tabs
        guard tabs.count > 1, let active = tabManager.activeTabId,
              let idx = tabs.firstIndex(where: { $0.id == active }) else { return }
        let next = tabs[(idx + 1) % tabs.count]
        tabManager.selectTab(id: next.id)
    }

    /// Moves to the previous tab, cycling to the last if at the beginning.
    public func selectPreviousTab() {
        let tabs = tabManager.tabs
        guard tabs.count > 1, let active = tabManager.activeTabId,
              let idx = tabs.firstIndex(where: { $0.id == active }) else { return }
        let prev = tabs[(idx - 1 + tabs.count) % tabs.count]
        tabManager.selectTab(id: prev.id)
    }

    /// Returns a display title for the given tab session.
    /// Priority: OSC-set title → cwd basename → "Tab N".
    public func title(for session: TabSession) -> String {
        // OSC-set title (non-empty string in session.title)
        if !session.title.isEmpty { return session.title }
        // cwd basename
        if let cwd = session.workingDirectory, !cwd.path.isEmpty {
            return cwd.lastPathComponent
        }
        // Fallback: "Tab N" (1-based index in the ordered list)
        let tabs = tabManager.tabs
        if let idx = tabs.firstIndex(where: { $0.id == session.id }) {
            return "Tab \(idx + 1)"
        }
        return "Tab"
    }

    // MARK: - Private subscription

    private func startSubscriptions() {
        // TabCreated
        let createdTask = Task { [weak self, eventBus] in
            let stream = await eventBus.stream(of: TabCreated.self)
            for await _ in stream {
                guard let self else { return }
                await MainActor.run { self.objectWillChange.send() }
            }
        }

        // TabClosed
        let closedTask = Task { [weak self, eventBus] in
            let stream = await eventBus.stream(of: TabClosed.self)
            for await _ in stream {
                guard let self else { return }
                await MainActor.run { self.objectWillChange.send() }
            }
        }

        // ActiveTabChanged
        let activeTask = Task { [weak self, eventBus] in
            let stream = await eventBus.stream(of: ActiveTabChanged.self)
            for await _ in stream {
                guard let self else { return }
                await MainActor.run { self.objectWillChange.send() }
            }
        }

        // TabTitleChanged — invalidate so `title(for:)` re-reads the new value.
        let titleTask = Task { [weak self, eventBus] in
            let stream = await eventBus.stream(of: TabTitleChanged.self)
            for await _ in stream {
                guard let self else { return }
                await MainActor.run { self.objectWillChange.send() }
            }
        }

        subscriptionTasks = [createdTask, closedTask, activeTask, titleTask]
    }
}
