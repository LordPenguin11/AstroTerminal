# Contributing to AstroTerminal

Thank you for helping build an open, extensible macOS terminal. This project is designed for **human and agent** contributors—please read the docs before opening large PRs.

## Quick links

- [Architecture](docs/architecture.md)
- [Extending (modules & commands)](docs/extending.md)
- [Design spec](docs/superpowers/specs/2026-05-26-astro-terminal-design.md)
- [Phase 0 tasks](docs/superpowers/tasks/00-index.md)

## Prerequisites

- macOS 14+
- Xcode 15+ with Swift 6
- Familiarity with Swift Package Manager

## Getting started

1. Fork and clone the repository.
2. Build packages: `swift build` from the repo root.
3. Open `Apps/AstroTerminal/AstroTerminal.xcodeproj` and run (**⌘R**).
4. Run tests: `swift test`.

## Project structure

```
Apps/AstroTerminal/          # macOS app (composition root)
Packages/
  AstroCore/                 # PTY, config, events (no SwiftUI)
  AstroKit/                  # FeatureRegistry, QuickCommandEngine
  AstroTerminalUI/           # SwiftUI shell, terminal, palette
  AstroProject/              # Phase 1 (future)
  AstroDiff/                 # Phase 2 (future)
  AstroFocus/                # Phase 3 (future)
docs/                        # Contributor documentation
```

## Dependency rules (enforced by review)

1. **AstroCore** must not import SwiftUI or feature packages.
2. **Feature packages** must not import each other—use `EventBus` in AstroCore.
3. **Public extension API** for contributors lives in **AstroKit** only.
4. Do not intercept `/` in the PTY (breaks vim search).
5. New behavior should register via **FeatureRegistry**, not ad-hoc switches in the app target.

## Working on Phase 0 MVP

Pick **one task** from [docs/superpowers/tasks/00-index.md](docs/superpowers/tasks/00-index.md):

1. Set status to `in_progress`.
2. Complete only that task’s scope.
3. Run its **Verification** section.
4. Set status to `done` and add a short note under **Agent notes**.

Human review is expected after tasks **01b**, **05b**, **10**, **11**, and **18**.

## Pull requests

- Keep PRs focused on a single task or logical fix.
- Include what you tested (commands, manual vim checklist if UI-related).
- Link the task ID (e.g. `Task 09a`) in the PR description.
- Do not add Phase 1+ features (explorer, diff, focus) during Phase 0 unless the spec is updated first.

## Code style

- Follow existing Swift naming and file layout in the package you touch.
- Prefer small, focused files over large god-objects.
- Add unit tests for AstroCore and AstroKit logic (config, command engine, tab manager).

## Architecture decisions

Significant choices go in [docs/adr/](docs/adr/) (see [ADR README](docs/adr/README.md)).

## Questions

Open a GitHub issue for bugs or design questions. For scope, check the [design spec](docs/superpowers/specs/2026-05-26-astro-terminal-design.md) first.
