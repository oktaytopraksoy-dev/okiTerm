# okiTerm

macOS terminal with a Claude Code side panel: usage limits, session cost/context, per-project
skills and plugins, a marketplace search, and notifications when Claude finishes or waits.
Near the usage limit it can continue the same session on a second Claude account, or hand off
to Codex with a summary.

The interface is in Turkish and English: it follows your macOS language, and can be switched in settings (⌘,).

## Requirements

- macOS 14+
- [Claude Code](https://claude.com/claude-code) (`claude` on your `PATH`)
- Optional: [Codex CLI](https://github.com/openai/codex) for the Codex handoff

## Build

Needs Swift 5.9+ (Xcode or Command Line Tools).

```sh
./build.sh        # builds okiTerm.app next to the script
./build.sh run    # builds and opens it
```

Version comes from the latest git tag (`git tag v0.2.0`), build number from the commit count.
Icon: `swift Icon/make-icon.swift` regenerates `Icon/AppIcon.icns`.

The app is ad-hoc signed, not notarized. A build you made yourself opens normally; a downloaded
copy is blocked by Gatekeeper until you run `xattr -cr okiTerm.app`.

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

## Credits

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza (MIT): terminal emulator
- [greg](https://github.com/zak799/greg) by Zak (MIT): the eye renderer in `Sources/GregKit` is a Swift port

## License

MIT, see [LICENSE](LICENSE).
