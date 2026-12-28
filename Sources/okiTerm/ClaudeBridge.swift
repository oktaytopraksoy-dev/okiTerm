import AppKit
import Foundation
import UserNotifications

/// The user's home. Honors $HOME (NSHomeDirectory doesn't), so Checks can run in a fake home.
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())

/// Glue between okiTerm and Claude Code, all through files in ~/.okiterm:
/// - claude is started with `--settings ~/.okiterm/claude-settings.json`, which adds a status line
///   and hooks (prompt, tool, notification, stop) for that run only (the user's ~/.claude/settings.json is untouched).
/// - The status line script saves Claude's status JSON to state/<tab>.json, then runs the user's
///   own status line so it still shows inside Claude.
/// - The hook script saves each event to state/<tab>.<pid>.event; the app picks them up, tracks what
///   claude is doing in the tab, and notifies.
/// Each tab's shell gets OKITERM_TAB=<id> so the scripts know which file to write.
enum ClaudeBridge {
    static let dir = home.appendingPathComponent(".okiterm")
    static let stateDir = dir.appendingPathComponent("state")
    static let settingsPath = dir.appendingPathComponent("claude-settings.json").path
    static let handoffScript = dir.appendingPathComponent("handoff.sh").path
    static let switchScript = dir.appendingPathComponent("switch.sh").path

    // MARK: Second Claude account (its own CLAUDE_CONFIG_DIR; the default account uses ~/.claude)

    static let mainConfigDir = home.appendingPathComponent(".claude").path
    static let secondConfigDir = home.appendingPathComponent(".claude-2").path

    /// Logged-in email of a config dir, nil if not logged in. The default dir keeps it in ~/.claude.json.
    /// The panel asks on every redraw and ~/.claude.json is hundreds of KB, so the answer is cached
    /// until the file's mtime or size changes: a stat per call instead of a full JSON parse.
    /// ponytail: unsynchronized cache, fine while every caller is on the main thread.
    static func email(configDir: String) -> String? {
        let file = configDir == mainConfigDir ? home.appendingPathComponent(".claude.json").path : configDir + "/.claude.json"
        let attrs = try? FileManager.default.attributesOfItem(atPath: file)
        let stamp = "\((attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? -1)/\(attrs?[.size] as? Int ?? -1)"
        if let hit = emailCache[file], hit.stamp == stamp { return hit.email }
        var email: String?
        if attrs != nil, let data = FileManager.default.contents(atPath: file),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            email = (json["oauthAccount"] as? [String: Any])?["emailAddress"] as? String
        }
        emailCache[file] = (stamp, email)
        return email
    }
    private static var emailCache: [String: (stamp: String, email: String?)] = [:]

    /// Config dir a session transcript belongs to; the default account when there is no session yet.
    static func configDir(of transcript: String?) -> String {
        transcript?.hasPrefix(secondConfigDir + "/") == true ? secondConfigDir : mainConfigDir
    }

    /// The other account's config dir for a session transcript (…/<config>/projects/<slug>/<id>.jsonl).
    /// ponytail: two accounts, flip between them; a list if a third ever shows up.
    static func otherConfigDir(of transcript: String) -> String? {
        guard transcript.hasSuffix(".jsonl"), transcript.contains("/projects/") else { return nil }
        return transcript.hasPrefix(secondConfigDir + "/") ? mainConfigDir : secondConfigDir
    }

    static func statusURL(_ tab: UUID) -> URL { stateDir.appendingPathComponent("\(tab).json") }
    /// Newest status from any tab: usage limits are per account, so every tab can show them.
    static let lastStatusURL = stateDir.appendingPathComponent("last.json")

    /// Writes the scripts on every launch so they always match this build.
    static func install() {
        let fm = FileManager.default
        try? fm.createDirectory(at: stateDir, withIntermediateDirectories: true)
        // Tab files left by a crash or kill belong to tabs that no longer exist. last.json stays:
        // usage limits are per account and still valid.
        for f in (try? fm.contentsOfDirectory(at: stateDir, includingPropertiesForKeys: nil)) ?? []
        where f.lastPathComponent != "last.json" {
            try? fm.removeItem(at: f)
        }
        let statusline = dir.appendingPathComponent("statusline.sh").path
        let hook = dir.appendingPathComponent("hook.sh").path

        let files: [String: String] = [
            statusline: """
            #!/bin/sh
            # okiTerm: keep Claude's status JSON for the side panel, then show the user's own status line.
            d="$HOME/.okiterm/state"
            f="$d/${OKITERM_TAB:-none}.json"
            cat > "$f.tmp" && cp "$f.tmp" "$f.last" && mv "$f.last" "$d/last.json" && mv "$f.tmp" "$f"
            [ -n "$OKITERM_USER_STATUSLINE" ] && sh -c "$OKITERM_USER_STATUSLINE" < "$f"
            exit 0
            """,
            // bash: started as `bash --rcfile` (non-login, so this file runs), which then loads the
            // user's login files itself. fish needs no file: it gets the wrapper via `fish -C`.
            dir.appendingPathComponent("bashrc").path: """
            [ -f /etc/profile ] && . /etc/profile
            for f in ~/.bash_profile ~/.bash_login ~/.profile; do [ -f "$f" ] && { . "$f"; break; }; done
            claude() { command claude --settings "$HOME/.okiterm/claude-settings.json" "$@"; }
            """,
            // Claude limit near: summarize the session (forked, original untouched), start Codex with it.
            handoffScript: """
            #!/bin/sh
            # okiTerm: hand a Claude session over to OpenAI Codex. Usage: handoff.sh <claude-session-id> [config dir]
            # The session lives under the account it ran on; the default account runs without CLAUDE_CONFIG_DIR.
            [ -n "$2" ] && [ "$2" != "$HOME/.claude" ] && export CLAUDE_CONFIG_DIR="$2"
            out="$HOME/.okiterm/handoff-$1.md"
            echo "okiTerm: \(L("Claude oturumu özetleniyor, Codex'e aktarılacak…", "summarizing the Claude session for Codex…"))"
            command claude -p --resume "$1" --fork-session "\(L("Claude kullanım limiti doluyor; bu iş OpenAI Codex'te devam edecek. Codex için devir notu yaz: amaç, yapılanlar (değişen dosyalar), şu anki durum, açık sorunlar/kararlar, sıradaki somut adımlar. Sadece markdown, giriş cümlesi yok, araç kullanma.", "The Claude usage limit is nearly reached; this work continues in OpenAI Codex. Write a handoff note for Codex: goal, what was done (changed files), current state, open issues/decisions, concrete next steps. Markdown only, no intro sentence, do not use tools."))" > "$out" && [ -s "$out" ] \\
              || { echo "\(L("özet alınamadı, Codex boş başlıyor", "no summary, starting Codex empty"))"; exec codex; }
            echo "\(L("özet", "summary")): $out"
            exec codex "\(L("Bu iş Claude Code'da başladı, aşağıdaki devir notuyla aynı şekilde devam et. Önce durumu doğrula, sonra sıradaki adımla devam et.", "This work started in Claude Code; continue it the same way using the handoff note below. Verify the state first, then go on with the next step."))

            $(cat "$out")"
            """,
            // Continue a session on the other Claude account: copy its transcript over, resume it there.
            switchScript: """
            #!/bin/sh
            # okiTerm: usage: switch.sh <transcript.jsonl> <target config dir>
            src="$1"; to="$2"
            id=$(basename "$src" .jsonl); dest="$to/projects/$(basename "$(dirname "$src")")"
            mkdir -p "$dest" && cp "$src" "$dest/" || { echo "\(L("oturum kopyalanamadı", "could not copy the session"))"; exit 1; }
            [ -d "${src%.jsonl}" ] && cp -R "${src%.jsonl}" "$dest/"
            # The default account must run without CLAUDE_CONFIG_DIR (its login is stored under that).
            if [ "$to" = "$HOME/.claude" ]; then unset CLAUDE_CONFIG_DIR; else export CLAUDE_CONFIG_DIR="$to"; fi
            echo "okiTerm: \(L("oturum diğer hesapta sürüyor", "session continues on the other account")) ($to)"
            exec claude --settings "$HOME/.okiterm/claude-settings.json" --resume "$id"
            """,
            hook: """
            #!/bin/sh
            # okiTerm: leave hook events for the app to pick up. One file each, renamed when complete, so
            # none overwrites another or is read half-written. Prints nothing: claude would read it.
            [ -n "$OKITERM_TAB" ] || exit 0
            f="$HOME/.okiterm/state/$OKITERM_TAB.$$"
            cat > "$f.tmp" && mv "$f.tmp" "$f.event"
            exit 0
            """,
        ]
        // zsh integration: each tab's shell starts with ZDOTDIR=~/.okiterm/zsh. These files load the
        // user's own zsh files unchanged, then wrap `claude` so a typed `claude` also feeds the panel.
        let zdir = dir.appendingPathComponent("zsh")
        try? fm.createDirectory(at: zdir, withIntermediateDirectories: true)
        let zsh: [String: String] = [
            ".zshenv": """
            # okiTerm: run the user's file from their own ZDOTDIR, then come back here for the next one.
            _oki_src() { ZDOTDIR="$OKITERM_USER_ZDOTDIR"; [ -f "$ZDOTDIR/$1" ] && . "$ZDOTDIR/$1"; ZDOTDIR="$HOME/.okiterm/zsh"; }
            _oki_src .zshenv
            """,
            ".zprofile": "_oki_src .zprofile",
            ".zshrc": """
            # macOS /etc/zshrc derived HISTFILE from our ZDOTDIR; point it back at the user's history.
            [ "$HISTFILE" = "$HOME/.okiterm/zsh/.zsh_history" ] && HISTFILE="$OKITERM_USER_ZDOTDIR/.zsh_history"
            _oki_src .zshrc
            # okiTerm: every claude run reports status/notifications to the okiTerm side panel.
            claude() { command claude --settings "$HOME/.okiterm/claude-settings.json" "$@"; }
            # okiTerm: arrow-key file picking. Tab opens the selectable list at once (not on the 2nd Tab),
            # and after `cd ` (or any `cmd `) ↓ opens it too; arrows move, ⏎ picks, esc/^G cancels.
            zmodload zsh/complist
            zstyle ':completion:*' menu select
            setopt menu_complete
            _oki_down_OB=${${(z)$(bindkey '^[OB')}[2]:-down-line-or-history}
            _oki_down_B=${${(z)$(bindkey '^[[B')}[2]:-down-line-or-history}
            _oki_down() {
              if [[ $LBUFFER == *' ' && -z $RBUFFER && -n ${LBUFFER// } ]]; then zle menu-complete
              elif [[ $KEYS == $'\\e[B' ]]; then zle $_oki_down_B
              else zle $_oki_down_OB; fi
            }
            zle -N _oki_down
            bindkey '^[OB' _oki_down
            bindkey '^[[B' _oki_down
            bindkey -M menuselect '^[' send-break
            """,
            ".zlogin": """
            _oki_src .zlogin
            # Done: nested shells use the user's own files again.
            ZDOTDIR="$OKITERM_USER_ZDOTDIR"
            unset -f _oki_src
            """,
        ]
        for (name, body) in zsh {
            try? body.write(to: zdir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }

        for (path, body) in files { try? body.write(toFile: path, atomically: true, encoding: .utf8) }

        let hookEntry: [[String: Any]] = [["hooks": [["type": "command", "command": "sh '\(hook)'", "timeout": 5]]]]
        let settings: [String: Any] = [
            "statusLine": ["type": "command", "command": "sh '\(statusline)'"],
            "hooks": ["UserPromptSubmit": hookEntry, "PostToolUse": hookEntry, "Notification": hookEntry, "Stop": hookEntry],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: settings, options: .prettyPrinted) {
            try? data.write(to: URL(fileURLWithPath: settingsPath))
        }
    }

    /// The user's own status line command, so okiTerm's wrapper can still run it.
    static var userStatusLine: String? {
        let url = home.appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let line = json["statusLine"] as? [String: Any]
        else { return nil }
        return line["command"] as? String
    }

    // MARK: Notifications

    static func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notify(tab: UUID, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["tab": tab.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        NSApp.requestUserAttention(.informationalRequest) // dock bounce, works even without permission
    }
}

/// Claude Code's status line JSON, read leniently: any field may be missing or null
/// (early in a session, after /compact, for API-key users), and one odd field must not
/// blank the whole panel, so no Codable here.
struct ClaudeStatus {
    let json: [String: Any]

    static func load(_ url: URL) -> ClaudeStatus? {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return ClaudeStatus(json: json)
    }

    private func value(_ path: [String]) -> Any? {
        path.reduce(json as Any?) { ($0 as? [String: Any])?[$1] }
    }
    func number(_ path: String...) -> Double? { (value(path) as? NSNumber)?.doubleValue }
    func string(_ path: String...) -> String? { value(path) as? String }

    var model: String? { string("model", "display_name") }
    var modelID: String? { string("model", "id") }
    var projectDir: String? { string("workspace", "project_dir") }
    var contextPercent: Double? { number("context_window", "used_percentage") }
    var contextTokens: Double? { number("context_window", "total_input_tokens") }
    var contextSize: Double? { number("context_window", "context_window_size") }
    var fiveHour: Double? { number("rate_limits", "five_hour", "used_percentage") }
    var fiveHourReset: Double? { number("rate_limits", "five_hour", "resets_at") }
    var week: Double? { number("rate_limits", "seven_day", "used_percentage") }
    var weekReset: Double? { number("rate_limits", "seven_day", "resets_at") }
    var sessionId: String? { string("session_id").flatMap { UUID(uuidString: $0) != nil ? $0 : nil } } // goes into a shell line
    var cwd: String? { string("cwd") }
    var transcriptPath: String? { string("transcript_path") }
    /// Usage of the fullest window, if it is at 85%+, with that window's reset time (so we warn once per window).
    var nearLimit: (percent: Double, reset: Double)? {
        let windows = [(fiveHour, fiveHourReset), (week, weekReset)].compactMap { p, r in p.map { ($0, r ?? 0) } }
        let now = Date().timeIntervalSince1970
        return windows.filter { $0.0 >= 85 && ($0.1 == 0 || $0.1 > now) }.max { $0.0 < $1.0 }
    }
    var cost: Double? { number("cost", "total_cost_usd") }
    var durationMs: Double? { number("cost", "total_duration_ms") }
    var linesAdded: Double? { number("cost", "total_lines_added") }
    var linesRemoved: Double? { number("cost", "total_lines_removed") }
}

/// A hook event as Claude Code sends it on stdin.
struct ClaudeEvent: Decodable {
    var hookEventName: String?
    var message: String?
    var notificationType: String?
    var agentId: String? // set when a subagent fired it
    var at: Date?        // filled in by take()

    /// A tab's waiting events, oldest first; their files are removed.
    static func take(_ tab: UUID) -> [ClaudeEvent] {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return ((try? fm.contentsOfDirectory(at: ClaudeBridge.stateDir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(tab.uuidString + ".") && $0.pathExtension == "event" }
            .map { ($0, (try? fm.attributesOfItem(atPath: $0.path)[.modificationDate]) as? Date ?? .distantPast) }
            .sorted { $0.1 < $1.1 }
            .compactMap { url, date in
                defer { try? fm.removeItem(at: url) }
                var event = (try? Data(contentsOf: url)).flatMap { try? decoder.decode(ClaudeEvent.self, from: $0) }
                event?.at = date
                return event
            }
    }
}

/// Backslash-escapes a path like Terminal.app does on drop. Control characters are removed
/// so a crafted file name can't press Return or end the bracketed paste.
func shellEscape(_ path: String) -> String {
    var out = ""
    for c in path where !c.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
        if " \t\\'\"`$&|;<>()[]{}*?!#~=^".contains(c) { out.append("\\") }
        out.append(c)
    }
    return out
}

/// The N of a `[Image #N]` label covering character `index` of `line`, as claude prints dropped images.
func imageRef(in line: String, at index: Int) -> Int? {
    let chars = Array(line)
    guard chars.indices.contains(index) else { return nil }
    let text = String(chars)
    for match in text.matches(of: #/\[Image #(\d+)\]/#) {
        let lo = text.distance(from: text.startIndex, to: match.range.lowerBound)
        let hi = text.distance(from: text.startIndex, to: match.range.upperBound)
        if (lo..<hi).contains(index) { return Int(match.output.1) }
    }
    return nil
}

/// The first row of claude's input box: the upper of its two lines, with the prompt right below it.
/// `rows` = one character per cell. nil while a dialog is open in its place, or it is scrolled away.
/// In a narrow terminal the /buddy pet is one line (`… [-]`) above the box: then that line's row.
func inputBoxTop(in rows: [[Character]]) -> Int? {
    func line(_ r: Int) -> Bool { rows[r].prefix(3) == ["─", "─", "─"] && rows[r].lazy.filter { $0 == "─" }.count >= 10 }
    guard let bottom = rows.indices.last(where: line),
          let top = rows[..<bottom].indices.last(where: line), rows[top + 1].first != " " else { return nil }
    return rows[max(top - 2, 0)..<top].firstIndex { String($0).trimmingCharacters(in: .whitespaces).hasSuffix("[-]") } ?? top
}

/// The rows of the text being typed: everything between the two lines of claude's input box, else the cursor's row.
func inputRows(cursor: Int, in rows: [[Character]]) -> ClosedRange<Int> {
    func line(_ r: Int) -> Bool { rows[r].prefix(3) == ["─", "─", "─"] }
    guard rows.indices.contains(cursor), !line(cursor), inputBoxTop(in: rows) != nil,
          let top = rows[..<cursor].indices.last(where: line), rows[top + 1].first != " ",
          let bottom = rows[cursor...].indices.first(where: line) else { return cursor...cursor }
    return (top + 1)...(bottom - 1)
}

/// Images claude was sent in a session, by their `[Image #N]` number: each user message in the
/// transcript lists its numbers in `imagePasteIds` and carries the images, in that order, as base64.
/// Covers ⌃V pastes and drops alike, and numbering that restarts with each session.
/// Reads only what was appended since the last call (transcripts grow to many MB).
/// ponytail: unsynchronized cache, main thread only.
enum TranscriptImages {
    private static var cache: [String: (offset: UInt64, images: [Int: Data])] = [:]

    static func of(_ path: String) -> [Int: Data] {
        var entry = cache[path] ?? (0, [:])
        guard let file = FileHandle(forReadingAtPath: path) else { return entry.images }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        if size < entry.offset { entry = (0, [:]) } // rewritten
        try? file.seek(toOffset: entry.offset)
        guard let data = try? file.readToEnd(), let lastNewline = data.lastIndex(of: 10) else { return entry.images }
        let complete = data[data.startIndex...lastNewline] // a half-written last line waits for the next call
        entry.offset += UInt64(complete.count)
        for line in complete.split(separator: 10) where line.range(of: Data("imagePasteIds".utf8)) != nil {
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let ids = json["imagePasteIds"] as? [Int],
                  let content = (json["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            let images = content.compactMap { block -> Data? in
                guard block["type"] as? String == "image",
                      let b64 = (block["source"] as? [String: Any])?["data"] as? String else { return nil }
                return Data(base64Encoded: b64)
            }
            for (id, image) in zip(ids, images) { entry.images[id] = image }
        }
        cache[path] = entry
        return entry.images
    }
}
