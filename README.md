# okiTerm

macOS terminal with a Claude Code side panel: usage limits, session cost/context, per-project
skills and plugins, a marketplace search, and notifications when Claude finishes or waits.

## Build

Needs macOS 14+ and Swift 5.9+ (Xcode or Command Line Tools).

```sh
./build.sh        # builds okiTerm.app next to the script
./build.sh run    # builds and opens it
```

Version comes from the latest git tag (`git tag v0.2.0`), build number from the commit count.
Icon: `swift Icon/make-icon.swift` regenerates `Icon/AppIcon.icns`.

## How it talks to Claude

Everything goes through files in `~/.okiterm` (rewritten on every launch):

| Path | What |
|---|---|
| `claude-settings.json` | Passed as `claude --settings`: adds a status line and Notification/Stop hooks for okiTerm runs only. `~/.claude/settings.json` is never touched. |
| `statusline.sh` | Saves Claude's status JSON to `state/<tab>.json`, then runs your own status line. |
| `hook.sh` | Saves hook events to `state/<tab>.event`; the app turns them into notifications. |
| `zsh/`, `bashrc` | Shell startup: load your own files, then wrap `claude` to add `--settings`. fish gets the wrapper via `fish -C`. |
| `keybindings.json` | Your shortcuts (edit in Settings, ⌘,). |
| `skills/` | Personal skill library for "kütüphaneden ekle". |
| `libraries.txt` | More skill library folders, one per line (`~` ok, `#` comments). |

Each tab's shell gets `OKITERM_TAB=<id>` so the scripts know which file to write.

## Skills and plugins

Per project: on = `.claude/skills/<name>`, off = `.claude/skills-disabled/<name>`.
Plugin toggles go to `.claude/settings.local.json`. Changes apply in a new Claude session.

## Checks

`Checks/run.sh` runs the self-checks in a throwaway `$HOME` (nothing on your machine is read or
changed). `build.sh` runs them before every build.
