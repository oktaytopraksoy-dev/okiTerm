import AppKit
import Foundation
import UserNotifications

/// The user's home. Honors $HOME (NSHomeDirectory doesn't), so Checks can run in a fake home.
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())

/// Glue between okiTerm and Claude Code, all through files in ~/.okiterm:
/// - claude is started with `--settings ~/.okiterm/claude-settings.json`, which adds a status line
///   and Notification/Stop hooks for that run only (the user's ~/.claude/settings.json is untouched).
/// - The status line script saves Claude's status JSON to state/<tab>.json, then runs the user's
///   own status line so it still shows inside Claude.
/// - The hook script saves the event to state/<tab>.event; the app picks it up and notifies.
/// Each tab's shell gets OKITERM_TAB=<id> so the scripts know which file to write.
enum ClaudeBridge {
    static let dir = home.appendingPathComponent(".okiterm")
    static let stateDir = dir.appendingPathComponent("state")
    static let settingsPath = dir.appendingPathComponent("claude-settings.json").path

    static func statusURL(_ tab: UUID) -> URL { stateDir.appendingPathComponent("\(tab).json") }
    /// Newest status from any tab: usage limits are per account, so every tab can show them.
    static let lastStatusURL = stateDir.appendingPathComponent("last.json")
    static func eventURL(_ tab: UUID) -> URL { stateDir.appendingPathComponent("\(tab).event") }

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
            cat > "$f.tmp" && cp "$f.tmp" "$d/last.json" && mv "$f.tmp" "$f"
            # Debug trail: proves Claude ran this script (kept to the last 50 lines).
            echo "$(date '+%F %T') tab=${OKITERM_TAB:-none}" >> "$HOME/.okiterm/statusline.log"
            tail -n 50 "$HOME/.okiterm/statusline.log" > "$d/.log" && mv "$d/.log" "$HOME/.okiterm/statusline.log"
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
            hook: """
            #!/bin/sh
            # okiTerm: leave Notification/Stop events for the app to pick up.
            [ -n "$OKITERM_TAB" ] && cat > "$HOME/.okiterm/state/$OKITERM_TAB.event"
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
            "hooks": ["Notification": hookEntry, "Stop": hookEntry],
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
    var projectDir: String? { string("workspace", "project_dir") }
    var contextPercent: Double? { number("context_window", "used_percentage") }
    var contextTokens: Double? { number("context_window", "total_input_tokens") }
    var contextSize: Double? { number("context_window", "context_window_size") }
    var fiveHour: Double? { number("rate_limits", "five_hour", "used_percentage") }
    var fiveHourReset: Double? { number("rate_limits", "five_hour", "resets_at") }
    var week: Double? { number("rate_limits", "seven_day", "used_percentage") }
    var weekReset: Double? { number("rate_limits", "seven_day", "resets_at") }
    var cost: Double? { number("cost", "total_cost_usd") }
    var durationMs: Double? { number("cost", "total_duration_ms") }
    var linesAdded: Double? { number("cost", "total_lines_added") }
    var linesRemoved: Double? { number("cost", "total_lines_removed") }
}

/// A hook event as Claude Code sends it on stdin.
struct ClaudeEvent: Decodable {
    var hookEventName: String?
    var message: String?

    static func take(_ url: URL) -> ClaudeEvent? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(ClaudeEvent.self, from: data)
    }
}
