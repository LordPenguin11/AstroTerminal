# CLAUDE.md — AstroTerminal

**Audience:** Claude Code / AI agents AND human contributors. Both must follow these rules.

This file is the **first thing you read** when starting any session in this repo. It is intentionally short. Deep guidance lives in [docs/development.md](docs/development.md).

---

## 1. What this project is

AstroTerminal is a **native macOS terminal** for project capsules: tabs + PTY + vim-safe, with a unified slash-command system surfaced through a Raycast-style `⌘K` palette and an astro command line.

- **Platform:** macOS 14+ only. No cross-platform.
- **Language:** Swift 6 with strict concurrency enabled.
- **Layout:** SPM modular monolith — `AstroCore` (no UI) → `AstroKit` (protocols) → `AstroTerminalUI` (views) → thin app target.
- **PTY / terminal view:** SwiftTerm (see [ADR 001](docs/adr/001-pty-swiftterm.md)).
- **Config:** TOML at `~/.config/astro/config.toml`.

Authoritative sources, in order:

1. [Design spec](docs/superpowers/specs/2026-05-26-astro-terminal-design.md) — what we are building.
2. [Phase 0 plan](docs/superpowers/plans/2026-05-26-phase-0-mvp.md) — how we ship MVP.
3. [Task index](docs/superpowers/tasks/00-index.md) — current step.
4. [Architecture](docs/architecture.md) and [Extending](docs/extending.md) — how the pieces fit.
5. [Development guide](docs/development.md) — patterns, examples, gotchas.

If this file disagrees with the spec, **fix one of them** — do not silently diverge.

---

## 2. Working rules (binding)

These are non-negotiable. They are not preferences.

### 2.1 Workflow

- **One task per session.** Pick the first `pending` task in [00-index.md](docs/superpowers/tasks/00-index.md) whose dependencies are `done`. Do not start work on a second task.
- **Set `in_progress` before you start, `done` only after Verification passes.** A task is not done until its Verification block exits 0.
- **Human review checkpoints are mandatory** at tasks **01b, 05b, 10, 11, 18**. Stop and surface results — do not chain into the next task.
- **No autonomous git commit / push / PR.** Read-only and local git (`git status`, `git diff`, `git add`) is fine. `git commit`, `git push`, `git tag`, `gh pr create` require an explicit, in-conversation user request **per action, per instance**. Permission to commit once is not permission to push.
- **No `--no-verify`, no `--no-gpg-sign`**, no skipping hooks unless the user explicitly asks for it.

### 2.2 Architecture

- **AstroCore MUST NOT import SwiftUI, AppKit, or SwiftTerm.** It is the testable, UI-free core. CI will grep for violations.
- **Feature packages MUST NOT import each other.** Communicate via the EventBus or shared services exposed through AstroKit protocols.
- **Public extension surface is AstroKit only.** App and features depend on AstroKit; AstroKit depends on AstroCore.
- **App target wires modules — no business logic.** Composition root only.

### 2.3 Concurrency (Swift 6 strict)

- **Stateful services are `actor` or `@MainActor`-isolated.** No plain classes with internal locks.
- **`SlashCommandDescriptor.handler` is `@Sendable`.** Everything it captures must be `Sendable` or actor-isolated.
- **`EventBus` is per-event typed `AsyncStream<E: Sendable>`** — not a heterogeneous callback bus. See [development.md §EventBus](docs/development.md#eventbus).
- **`import SwiftTerm` uses `@preconcurrency`** in any wrapper until SwiftTerm declares Swift 6 annotations.

### 2.4 Commands and PTY safety

- **All app actions go through `QuickCommandEngine` + `FeatureRegistry`.** No ad-hoc switches in the app target. The `⌘K` palette and (future) keybindings all execute the same descriptors. (The originally-planned "astro line" surface was dropped in spec revision 2026-05-27 — palette only.)
- **The PTY MUST NOT intercept `/`.** Vim search is `/`. The palette is a separate input surface, never inside the terminal buffer.
- **Keybindings register through `KeybindingProvider`** (not hardcoded in handlers).

### 2.5 Scope guardrails (Phase 0)

Not in Phase 0, do not build: splits (Phase 0.1), explorer (Phase 1), diff (Phase 2), focus/Pomodoro (Phase 3), global hotkey, third-party plugins, in-app file search beyond commands, built-in AI chat.

If a task seems to require Phase 1+ scope, stop and surface it — do not silently expand.

### 2.6 Test-Driven Development (mandatory)

**Effective from Task 02 onward.** Every implementation task in this repo follows the [`superpowers:test-driven-development`](file:///Users/longvo/.claude-shared/plugins/cache/claude-plugins-official/superpowers/5.1.0/skills/test-driven-development/SKILL.md) workflow. Invoke that skill **once at the start of every implementation session**, before touching code.

**The iron law:**

```
NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST
```

If you write code before the test, **delete it and start over** — don't "keep it as reference", don't "adapt it" while writing tests. Delete means delete.

**Per task, you MUST run the full RED → GREEN → REFACTOR cycle for every behavior:**

1. **RED.** Write one minimal failing test that names a single behavior.
2. **Verify RED.** Run the test, **watch it fail**, confirm the failure message is what you expected. If the test errors (typo, missing import) instead of fails (assertion), fix the test until it fails cleanly. If the test passes immediately, you're testing existing behavior — rewrite the test.
3. **GREEN.** Write the minimum production code to pass the test. No extra features. No "while I'm here" cleanups. Just enough to flip the assertion.
4. **Verify GREEN.** Run the test, watch it pass. Run the package's test suite, confirm nothing else broke.
5. **REFACTOR.** Optional: rename, extract helpers, remove duplication. Tests stay green.
6. **Next behavior.** Repeat from RED.

**Carve-outs (do not require tests-first):**

- Scaffolding-only tasks: 01a (SPM manifests + placeholder enums) and 01b (Xcode wizard output) — already done, exempt.
- `Package.swift` manifests, `.gitignore`, `LICENSE`, ADRs, design docs — configuration and prose.
- The Task 05a SwiftTerm **spike** — explicitly a throwaway probe; its replacement (Task 05b) is fully TDD.

**Everything else is TDD.** Including: protocol definitions used at runtime (test against a stub conformer), enum types with computed properties, view-model logic, parsers, command handlers, the EventBus, every `actor` method, every `@MainActor` class. If the code can throw, return, or mutate state, it has a test that drove its creation.

**Test naming.** XCTest method names read as sentences describing the behavior:

```swift
func test_parser_strips_leading_slash() { … }
func test_engine_returns_failure_for_unknown_command() { … }
func test_bus_unregisters_stream_when_consuming_task_cancels() { … }
```

Not `testParse1()` or `testEngine()`.

**Mocks are the last resort,** not the default. Real code first. Use protocol-based dependency injection (`actor`-isolated services, in-test stubs) before reaching for a mocking library. See [development.md §9](docs/development.md#9-testing-strategy).

**Common rationalizations that mean STOP and start over:** "too simple to test", "I'll test after", "I already manually tested it", "deleting hours of work is wasteful", "TDD is dogmatic". All sunk-cost or process-aversion thinking. The skill enumerates these; read it.

---

## 3. Critical thinking, not agreement

This repo's working culture (echoing the user's global `~/.claude/CLAUDE.md`):

- Lead with substance, not validation. If a task, spec line, or user instruction looks wrong, **say so first** with concrete reasoning, then propose a better alternative.
- Address root causes. Do **not** present band-aids as the recommended path. If a quick fix is genuinely necessary (hard deadline), present the proper solution first and label the workaround as temporary debt.
- If pushed back on, only change position when the new argument or evidence is stronger — and state what changed your mind.

---

## 4. Before you write code

Run this checklist mentally on every task:

- [ ] Read the task file end-to-end, including **Out of scope**.
- [ ] Read referenced spec sections.
- [ ] Confirm dependency tasks are `done`.
- [ ] Note Verification commands you will need to run.
- [ ] Note which files you expect to touch — if it touches a file outside the task's listed scope, stop.
- [ ] **For implementation tasks: invoke the `superpowers:test-driven-development` skill** before touching any production source. If you skip this and write production code first, see §2.6 — delete and start over.
- [ ] Confirm the task's package has a `testTarget` declared in its `Package.swift` (or add one as the first edit of the session — this is itself a test-enabling step, not production code).

---

## 5. Pointers

| Need | Read |
|------|------|
| Why are we building this? | [Design spec](docs/superpowers/specs/2026-05-26-astro-terminal-design.md) §§1–5 |
| Where does code live? | [docs/architecture.md](docs/architecture.md) |
| How do I add a command or module? | [docs/extending.md](docs/extending.md) |
| Concurrency / EventBus / patterns | [docs/development.md](docs/development.md) |
| What task to do next | [docs/superpowers/tasks/00-index.md](docs/superpowers/tasks/00-index.md) |
| User-facing build & run | [README.md](README.md) |
| Contribution rules for humans | [CONTRIBUTING.md](CONTRIBUTING.md) |

---

## 6. Reporting back

When you finish a task:

1. Run the task's **Verification** block.
2. **For implementation tasks (TDD):** the report MUST include evidence the workflow was followed — the first failing-test output you saw for each behavior (the RED you watched fail) **and** the final all-green output. A green-only report is rejected; it doesn't prove you started from RED.
3. If green: set status `done` in [00-index.md](docs/superpowers/tasks/00-index.md) and add a one-line **Agent note** for anything non-obvious (e.g. "used TOMLKit 0.6.0; bumped because 0.5 has Swift 6 warnings").
4. If red: leave status `in_progress`, describe the failure, do not mark done.
5. Summarize in chat: what changed (one paragraph) + verification output + next recommended task.

Never claim a task done because the code compiles. **Done = Verification block passes AND TDD cycle followed.**
