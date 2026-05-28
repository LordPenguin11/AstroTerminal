# AstroTerminal

A fast, native **macOS terminal** for deep work: shell and **vim** at the center, with a Raycast-style command palette (`⌘K`) and (later) project capsule features — file explorer, diff, and focus mode.

**Status:** Phase 0 MVP in development (terminal + tabs + commands).

## Features (planned / in progress)

| Phase | What you get |
|-------|----------------|
| **0 — MVP** | Tabs, PTY, `⌘K` palette, `/config`, themes |
| **0.1** | Split panes |
| **1** | Project folder, explorer, open in vim |
| **2** | Git diff pane |
| **3** | Pomodoro / focus mode |

See [docs/roadmap.md](docs/roadmap.md) for detail.

## Requirements

- macOS 14+
- Xcode 15+ (Swift 6)
- Apple Silicon or Intel Mac

## Build & run

> Implementation follows [agent tasks](docs/superpowers/tasks/00-index.md). The Phase 0 MVP is still under active development; features land task-by-task.

1. Clone the repo.
2. Open **`Apps/AstroTerminal/AstroTerminal.xcodeproj`** in Xcode.
3. Press **⌘R** to run.

Build Swift packages from the repo root:

```bash
swift build
swift test
```

## Configuration

User config: `~/.config/astro/config.toml`

See [docs/configuration.md](docs/configuration.md).

## Documentation

| Doc | Description |
|-----|-------------|
| [docs/README.md](docs/README.md) | Documentation index |
| [docs/architecture.md](docs/architecture.md) | Packages, dependencies, data flow |
| [docs/extending.md](docs/extending.md) | Add a feature module or command |
| [docs/roadmap.md](docs/roadmap.md) | Phases and scope |
| [Design spec](docs/superpowers/specs/2026-05-26-astro-terminal-design.md) | Full product + technical design |
| [MVP tasks](docs/superpowers/tasks/00-index.md) | Agent/human implementation checklist |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Known limitations (Phase 0)

- **IME composition not visualized** (Vietnamese, Japanese, Chinese, Korean, etc.). The terminal engine ([SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)) leaves the marked-text portion of `NSTextInputClient` stubbed upstream — composing characters aren't drawn while you type, though final committed text reaches the shell correctly. Tracking via an upstream issue; revisit in Phase 1+. Workaround: switch to a non-composing input method or commit each character before continuing.
- **No app sandboxing.** Running an interactive shell is incompatible with macOS App Sandbox (`tcsetpgrp` is blocked, see [ADR 001](docs/adr/001-pty-swiftterm.md)). Matches every other production macOS terminal (iTerm2, Warp, Ghostty, Alacritty).

## License

MIT — see [LICENSE](LICENSE).
