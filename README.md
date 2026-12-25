# okiTerm

A macOS terminal for coding CLIs: Claude Code, Codex, opencode, Gemini CLI and pi.

![Claude Code adds an option to a script and tests it, while the side panel shows usage, both running sessions, cost and the changed file](docs/demo.gif)

```sh
curl -fsSL https://raw.githubusercontent.com/oktaytopraksoy-dev/okiTerm/main/install.sh | sh
```

## What it does

- **Side panel:** model, context, cost, git changes with diffs, and every running session with what it is doing
  (`▸` working, `✓` your turn, `!` needs approval). A notification when one finishes or waits.
- **Tabs come back** after a relaunch, with the sessions that ran in them.
- **Split panes:** ⌘D right, ⇧⌘D down, ⇧⌘G puts all tabs of a project on one screen.
- **With Claude Code also:** usage limits, subagents, skills and plugins per project, a marketplace search. Near the
  usage limit it can continue the session on a second account, or hand it to Codex with a summary.
- **Looks:** dark and light color schemes, and an ASCII eye that follows the mouse, in many styles.
- **Your own character:** a picture of your choice above Claude's input box, its eyes following the mouse
  ([how to add one](#a-character-above-claudes-input-box)).
- **Stream mode** (⇧⌘H) hides emails, project names and paths in okiTerm's own UI (not what programs print in the
  terminal).

The interface is in Turkish and English: it follows your macOS language, and can be switched in settings (⌘,).

| | |
|---|---|
| **Split panes**<br>![Claude Code and a shell side by side](docs/split.png) | **Git changes with diffs**<br>![Diff of a changed file over the terminal](docs/diff.png) |
| **Light themes, and a drawer for the project's `TODO.md`**<br>![Light color scheme with the todo list on the left](docs/light.png) | **An eye that follows the mouse,** here with six styles and themes<br>![ASCII eye looking around while its style and the color scheme change](docs/eyes.gif) |

Recorded in okiTerm with a sample project and account; the Claude Code session is a scripted replay.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/oktaytopraksoy-dev/okiTerm/main/install.sh | sh
```

Needs macOS 14 or later, on Apple silicon or Intel. Run it again to update. It downloads `okiTerm.dmg` from the
[latest release](https://github.com/oktaytopraksoy-dev/okiTerm/releases/latest), checks its SHA-256 and copies the app to
`/Applications`.

You can also download the DMG yourself. The app is ad-hoc signed, not notarized, so macOS blocks a copy downloaded
with a browser the first time: allow it in System Settings > Privacy & Security > Open Anyway.

Then install any of the CLIs above; okiTerm finds them the way your shell does (npm, nvm, Homebrew, native).

To remove it: quit okiTerm, then

```sh
rm -rf /Applications/okiTerm.app ~/.okiterm
defaults delete dev.oktay.okiterm
```

okiTerm does not change your shell files or Claude's settings, so there is nothing to undo there.

## What works with which CLI

| | Claude Code | Codex | opencode | Gemini CLI | pi |
|---|---|---|---|---|---|
| Start, model list, reopen the session | ✓ | ✓ | ✓ | ✓ | ✓ |
| Working / your turn, notification when done | ✓ | ✓ | ✓ | ✓ | ✓ |
| Needs approval | ✓ | – | – | – | – |
| Context | % | % | tokens | tokens | tokens |
| Cost | ✓ | – | ✓ | – | ✓ |
| Usage limits | ✓ | ✓ | – | – | – |
| Effort | ✓ | ✓ | – | – | ✓ |
| Second account, subagents, skills, marketplace | ✓ | – | – | – | – |

Claude Code is the one used daily. Gemini CLI and pi support follows their documented file formats and has not been
tried with the real programs yet; please open an issue if something is off.

Two tabs running the same CLI (other than Claude) in the same folder can be told apart only by when their
sessions started. To add a CLI, write an `AgentCLI` in `Sources/okiTerm/Agents.swift`.

## Make it yours

**Without building:** put a script in `~/.okiterm/boxes` and its output becomes a box in the side panel; put a JSON
file in `~/.okiterm/themes` and it becomes a color scheme. Both show up right away and survive updates. The easy way is
to let your coding CLI do it: click `[ + have a box written ]` in the panel, or ask it to read
`~/.okiterm/EXTENDING.md`, which describes both formats. A new box runs only after you turn it on in the panel; it
has all of your permissions, so read scripts from others first.

### A character above Claude's input box

okiTerm can show a character in the corner above Claude's input box. Its eyes follow the mouse, a click sets it on fire
for two seconds, and it fades while text runs under it. No characters ship with okiTerm: you add your own pictures.

![A robot above the input box follows the mouse with its eyes, then bursts into flames](docs/character.gif)

Make a folder per character, `~/.okiterm/characters/<id>/`, with:

| File | What |
|---|---|
| `face.png` | The character, with a transparent background |
| `iris0.png`, `iris1.png` | The part of each eye that moves, a square picture |
| `mask0.png`, `mask1.png` | Each eye's opening, opaque where the iris may show; same size as the face |
| `info.json` | Name, sizes and eye positions |

```json
{
  "name": "My character",
  "width": 240, "height": 280,
  "moveX": 6, "moveY": 4,
  "aura": ["FF3A20", "FFC040"],
  "eyes": [{ "x": 70, "y": 120, "size": 30 }, { "x": 140, "y": 120, "size": 30 }]
}
```

Sizes are in face pixels, with `x` and `y` from the top left to the iris square. `moveX` and `moveY` are how far an iris
travels; `aura` is the flame's outer and inner color (optional). Restart okiTerm, then pick the character in
settings (⌘,) under "claude character".

### Anything else

Clone the repository, start your CLI in it and say what you want. `AGENTS.md` / `CLAUDE.md` tell it
where things are. `./build.sh run` builds and opens your version. The installer replaces
`/Applications/okiTerm.app`, so keep your own build elsewhere, and update with `git pull` instead.

## Build

Needs Swift 6.2 or later (Xcode 26, or its Command Line Tools), because SwiftTerm does. With an older Xcode, install
the release instead.

```sh
./build.sh        # builds okiTerm.app next to the script
./build.sh run    # builds and opens it
./build.sh dmg    # Apple silicon + Intel, packed as okiTerm.dmg
```

GitHub Actions builds and checks every push to `main` and every pull request. Pushing a version tag (`git tag v0.2.0 && git push
origin v0.2.0`) publishes a release with the DMG.

Version comes from the latest git tag (`git tag v0.2.0`), build number from the commit count.
Icon: `swift Icon/make-icon.swift` regenerates `Icon/AppIcon.icns`.

## How it talks to Claude

Everything goes through files in `~/.okiterm` (okiTerm's own are rewritten on every launch, yours are kept):

| Path | What |
|---|---|
| `claude-settings.json` | Passed as `claude --settings`: adds a status line and hooks (UserPromptSubmit, PostToolUse, Notification, Stop) for okiTerm runs only. `~/.claude/settings.json` is never touched. |
| `statusline.sh` | Saves Claude's status JSON to `state/<tab>.json`, then runs your own status line. |
| `hook.sh` | Saves each hook event to `state/<tab>.<pid>.event`; the app turns them into the session state and notifications. |
| `zsh/`, `bashrc` | Shell startup: load your own files, then wrap `claude` to add `--settings`. fish gets the wrapper via `fish -C`. |
| `keybindings.json` | Your shortcuts (edit in Settings, ⌘,). |
| `skills/` | Personal skill library for "add from library". |
| `libraries.txt` | More skill library folders, one per line (`~` ok, `#` comments). |
| `boxes/`, `themes/`, `EXTENDING.md` | Your panel boxes and color schemes, and how to write them. |
| `characters/<id>/` | A picture above Claude's input box, its eyes following the mouse ([format](#a-character-above-claudes-input-box)). None ship with okiTerm. |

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
