# okiTerm

macOS terminal (SwiftTerm + SwiftUI) with a side panel for coding CLIs. Build: `./build.sh run`.
`AGENTS.md` is a link to this file.

## Before you change the source
A panel box or a color scheme needs no build: see `~/.okiterm/EXTENDING.md` (its text is in `Extensions.swift`).

## Commands
- `./build.sh run` builds `okiTerm.app` here and opens it. It replaces a running copy's files: ask first if the user is working inside it.
- `swift build` only compiles. Needs Swift 6.2 (Xcode 26).
- `Checks/run.sh` runs the self-checks in a throwaway `$HOME`; `build.sh` runs them too. New logic gets an `assert` in `Checks/main.swift`. Only files listed in `Checks/run.sh` are compiled there, so keep them free of SwiftUI and SwiftTerm.

## Where things are (`Sources/okiTerm/`)
| File | What |
|---|---|
| `okiTerm.swift` | App, windows, `Tabs`, `Session` (one per tab), tab bar, model menu |
| `SidePanel.swift`, `MonitorViews.swift` | The panel: `PanelModel` (data, keyboard), `Box`, `NavRow`, `Gauge`; `Ansi` = the theme's colors |
| `Monitor.swift` | Data behind the panel: saved tabs, git, Codex limits, subagents, stream mode |
| `Agents.swift` | One `AgentCLI` per coding CLI. A new CLI: add a struct here and list it in `agentCLIs` |
| `ClaudeBridge.swift` | Files in `~/.okiterm`: hooks, status line, shell startup |
| `Extensions.swift`, `ExtensionViews.swift` | User boxes and color schemes |
| `Theme.swift` | Built-in color schemes, fonts |
| `Keys.swift` | Shortcuts (`Action`) and the settings window |
| `Drop.swift` | The terminal view: drag and drop, image thumbnails |
| `Buddy.swift` | The character above Claude's input box |
| `Skills.swift`, `Todo.swift`, `Watch.swift` | Skills and plugins, TODO.md, file watching |
| `../GregKit/` | The ASCII eye; a new style goes in `EyeStyle.swift` |

## Rules
- Every UI string in both languages: `L("Türkçe", "English")`.
- Colors only from `Ansi`, so light themes work. Names, emails and paths go through `StreamMode.hide`.
- A clickable panel row is a `NavRow(id:)` plus an item with the same id in `PanelModel.items`; otherwise the keyboard can't reach it.
- Never touch `~/.claude/settings.json`. No polling: use `FileWatcher`.
- Slow work (git, scripts, log files) stays off the main thread.
- `ponytail:` comments mark deliberate shortcuts.

## Eksik takibi
- `TODO.md` projedeki eksiklerin tek listesi. Oturum başında oku.
- Çalışırken unutulan / yarım kalan / sonraya bırakılan bir şey fark edersen hemen `TODO.md`'ye ekle.
- Bir maddeyi bitirince `[x]` yap. Oturum sonunda listeyi güncelle.
