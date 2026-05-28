# Contributing to AstroTerminal

Bug reports, feature ideas, and PRs are all welcome.

Before opening a non-trivial PR, please open an Issue or Discussion first so we can agree on the approach. Small fixes (typos, obvious bugs, missing test coverage) can go straight to a PR.

## Prerequisites

- macOS 14 (Sonoma) or later
- Xcode 16+ with Swift 6
- Familiarity with Swift Package Manager helps but is not required

## Getting set up

```bash
git clone https://github.com/LordPenguin11/AstroTerminal.git
cd AstroTerminal
open Apps/AstroTerminal/AstroTerminal.xcodeproj
```

Press `⌘R` in Xcode to run. Press `⌘U` to run tests. From the command line:

```bash
swift build
swift test
```

## Project structure

```
Apps/AstroTerminal/          # SwiftUI App + menu commands (composition root only)
Packages/
  AstroCore/                 # PTY, EventBus, ConfigService, TabManager (no UI)
  AstroKit/                  # FeatureRegistry, QuickCommandEngine, protocols (no AppKit/SwiftUI)
  AstroTerminalUI/           # SwiftUI shell, terminal surface, palette, themes
```

## Layering rules (enforced by CI)

These rules keep the modular boundaries honest. CI grep-greps every PR for violations.

1. **`AstroCore` imports no UI framework.** Not `SwiftUI`, not `AppKit`, not `SwiftTerm`.
2. **`AstroKit` imports no UI framework.** Not `SwiftUI`, not `AppKit`.
3. **The app target does not import `AstroCore` directly.** Everything goes through `AstroTerminalUI`'s `AppEnvironment` seam.
4. **Feature packages do not import each other.** They communicate via `EventBus` events or `AstroKit` protocols.
5. **Do not intercept `/` in the PTY.** Vim search depends on it reaching the shell.
6. **New behavior registers through `FeatureRegistry` and `QuickCommandEngine.consume(registry)`.** No ad-hoc `switch` statements in the app target.

## Testing

This codebase follows **test-driven development** for non-trivial implementation work:

1. Write a failing test that names a single behavior.
2. Run the test, watch it fail with a clear assertion.
3. Write the minimum code to flip the assertion green.
4. Run the test, confirm it passes. Refactor if helpful.

Carve-outs (no test required): scene wiring, config-only changes, deletion of dead code, comment-only changes.

In a PR, include the test output you observed — both the initial failure and the final green run. PRs that ship production code without any failing-test-first evidence will be asked to add it.

Pre-PR checklist:

```bash
swift test --package-path Packages/AstroCore
swift test --package-path Packages/AstroKit
swift test --package-path Packages/AstroTerminalUI
xcodebuild -project Apps/AstroTerminal/AstroTerminal.xcodeproj -scheme AstroTerminal -configuration Debug build
```

All four should succeed.

## Pull requests

- Keep the PR focused on one logical change.
- Reference the related Issue with `Fixes #N` in the PR body.
- The PR template walks you through the test plan + boundary checks. Please fill it in.
- If a PR touches the public Swift API of `AstroCore` or `AstroKit`, note the change explicitly — downstream feature packages depend on those surfaces.

## Code style

- Follow existing Swift naming and file layout in the package you touch.
- Prefer small, focused files. If a file you're editing already feels large, factor while you're there — but as a separate commit, not bundled with a behavior change.
- Comments explain **why**, not what. Don't restate the code. Don't reference the current PR or task — those belong in the PR body.
- Strict Swift 6 concurrency. Stateful types are `actor` or `@MainActor`-isolated. Avoid `@unchecked Sendable`.

## Architectural decisions

Significant choices (new dependencies, threading model changes, scope expansions) deserve an ADR-style write-up in the PR description: what, why, what alternatives were considered.

## Reporting bugs

Use the [bug report issue template](.github/ISSUE_TEMPLATE/bug_report.md). Include macOS version, AstroTerminal version, and console output if relevant:

```bash
log show --predicate 'subsystem == "com.astroterminal.ui"' --last 5m
```

## Security issues

If you find a security issue (e.g. arbitrary code execution via OSC escape sequences, PTY hijacking, sandbox bypass that should not exist), please report it privately to **kafka110691@gmail.com** rather than opening a public Issue. We'll coordinate disclosure.

## Code of Conduct

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

By contributing you agree that your contributions will be licensed under the [MIT License](LICENSE).
