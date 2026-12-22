import Foundation

// What the panel's session list, agents, git and Codex boxes read. No UI here, so Checks can run it.

// MARK: - Session state

/// What claude is doing in a tab, from its hook events.
enum ClaudeState: String {
    case none, working, yourTurn, needsYou

    /// The state after `event`. Subagents fire hooks too; they say nothing about the main session.
    func after(_ event: ClaudeEvent) -> ClaudeState {
        guard event.agentId == nil || event.hookEventName == "Notification" else { return self }
        switch event.hookEventName {
        case "UserPromptSubmit", "PostToolUse": return .working
        case "Stop": return .yourTurn
        case "Notification":
            switch event.notificationType {
            case "idle_prompt": return .yourTurn
            case "auth_success": return self
            default: return .needsYou
            }
        default: return self
        }
    }

    var label: String {
        switch self {
        case .none: ""
        case .working: L("çalışıyor", "working")
        case .yourTurn: L("sıra sende", "your turn")
        case .needsYou: L("onay bekliyor", "needs approval")
        }
    }
}

/// Last `bytes` of a file as whole lines (the first, probably cut one is dropped).
func tailLines(_ path: String, bytes: UInt64) -> [Data] {
    guard let file = FileHandle(forReadingAtPath: path) else { return [] }
    defer { try? file.close() }
    let size = (try? file.seekToEnd()) ?? 0
    let start = size > bytes ? size - bytes : 0
    try? file.seek(toOffset: start)
    let lines = ((try? file.readToEnd()) ?? Data()).split(separator: 10)
    return start > 0 ? Array(lines.dropFirst()) : lines
}

private let isoTime: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

/// Esc fires no hook, but claude writes a line to the transcript: was there one after `since`?
func interrupted(_ transcript: String, since: Date) -> Bool {
    let marker = Data(#""text":"[Request interrupted by user"#.utf8)
    return tailLines(transcript, bytes: 16384).contains { line in
        guard line.range(of: marker) != nil,
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              json["type"] as? String == "user", let time = json["timestamp"] as? String else { return false }
        return (isoTime.date(from: time) ?? .distantPast) > since
    }
}

// MARK: - Saved tabs

/// A tab as kept across launches; `resume` brings back the claude session that ran in it.
struct SavedTab: Codable, Equatable {
    var dir: String
    var resume: Resume?
    var split: Int?       // tabs with the same number share the window
    var stacked: Bool?    // that split is top/bottom

    struct Resume: Codable, Equatable {
        var transcript: String, model: String?

        /// Shell line that reopens the session on its own account; nil when its transcript is gone.
        var command: String? {
            let id = ((transcript as NSString).lastPathComponent as NSString).deletingPathExtension
            guard UUID(uuidString: id) != nil, FileManager.default.fileExists(atPath: transcript) else { return nil }
            let config = ClaudeBridge.configDir(of: transcript)
            return (config == ClaudeBridge.mainConfigDir ? "" : "CLAUDE_CONFIG_DIR=\(shellEscape(config)) ")
                + "claude --resume \(id)" + (model.map { " --model \(shellEscape($0))" } ?? "")
        }
    }
}

// MARK: - Subagents

/// A subagent of a claude session: <session>/subagents/agent-<id>.meta.json + .jsonl.
struct Subagent: Identifiable, Equatable {
    let id: String, type: String, task: String
    let started: Date
    let tool: String? // the last tool it called

    /// Running ones, oldest first, and how many have finished.
    /// ponytail: an agent killed without its "finished" mark counts as running until it has been
    /// silent for 10 minutes; a single tool call longer than that hides it too.
    static func scan(transcript: String, now: Date = Date()) -> (running: [Subagent], finished: Int) {
        let dir = URL(fileURLWithPath: String(transcript.dropLast(".jsonl".count))).appendingPathComponent("subagents")
        var running: [Subagent] = [], finished = 0
        for meta in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where meta.lastPathComponent.hasSuffix(".meta.json") {
            if done.contains(meta.path) { finished += 1; continue }
            guard let data = try? Data(contentsOf: meta),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if json["finished"] as? Bool == true { done.insert(meta.path); finished += 1; continue }
            let id = String(meta.lastPathComponent.dropLast(".meta.json".count))
            let log = dir.appendingPathComponent(id + ".jsonl").path
            let attrs = try? FileManager.default.attributesOfItem(atPath: log)
            guard let touched = attrs?[.modificationDate] as? Date, now.timeIntervalSince(touched) < 600 else { continue }
            running.append(Subagent(id: id, type: json["agentType"] as? String ?? "agent",
                                    task: json["description"] as? String ?? "",
                                    started: attrs?[.creationDate] as? Date ?? touched, tool: lastTool(log)))
        }
        return (running.sorted { $0.started < $1.started }, finished)
    }
    private static var done: Set<String> = [] // finished stays finished: don't parse those again

    private static func lastTool(_ log: String) -> String? {
        for line in tailLines(log, bytes: 65536).reversed() where line.range(of: Data(#""tool_use""#.utf8)) != nil {
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let content = (json["message"] as? [String: Any])?["content"] as? [[String: Any]],
                  let use = content.last(where: { $0["type"] as? String == "tool_use" }) else { continue }
            return use["name"] as? String
        }
        return nil
    }
}

// MARK: - Git

struct GitStatus: Equatable {
    struct File: Identifiable, Equatable {
        let code: String, path: String // code: porcelain XY, e.g. " M", "??"
        var id: String { path }
    }
    var branch: String, files: [File]

    /// Parses `git status --porcelain=v1 --branch -z`.
    static func parse(_ out: String) -> GitStatus {
        var result = GitStatus(branch: "", files: [])
        var fields = out.split(separator: "\0").makeIterator()
        while let f = fields.next() {
            let code = String(f.prefix(2)), rest = String(f.dropFirst(3))
            if code == "##" { result.branch = rest; continue }
            if code.contains("R") || code.contains("C") { _ = fields.next() } // the old name follows
            result.files.append(File(code: code, path: rest))
        }
        return result
    }

    /// nil outside a repository. Blocking: call off the main thread.
    static func load(_ project: URL) -> GitStatus? {
        let r = run(["status", "--porcelain=v1", "--branch", "-z"], in: project)
        return r.ok ? parse(r.out) : nil
    }

    /// Everything that changed in `file` since the last commit. Blocking.
    static func diff(_ file: File, in project: URL) -> String {
        let spec = ":(top,literal)\(file.path)"
        if file.code != "??" {
            let r = run(["diff", "--no-ext-diff", "--no-textconv", "HEAD", "--", spec], in: project)
            return r.ok || !r.out.isEmpty ? r.out : r.err
        }
        if file.path.hasSuffix("/") { // untracked folder: what is in it
            return run(["ls-files", "--others", "--exclude-standard", "--full-name", "--", spec], in: project).out
        }
        let top = run(["rev-parse", "--show-toplevel"], in: project).out.trimmingCharacters(in: .newlines)
        // Exits 1 when the files differ, which they always do.
        return run(["diff", "--no-ext-diff", "--no-textconv", "--no-index", "--", "/dev/null", top + "/" + file.path], in: project).out
    }

    /// fsmonitor off: it can name a program in the repo's own config, and this runs just by opening a folder.
    private static func run(_ args: [String], in dir: URL) -> (ok: Bool, out: String, err: String) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", dir.path] + args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = err
        guard (try? p.run()) != nil else { return (false, "", "git?") }
        // ponytail: stdout first, then stderr; git writes only a few lines there, far below a pipe's buffer.
        let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }
}

/// `git diff` output as rows for the modal. Text that is no diff (folder listing, error) stays as notes.
struct Diff {
    enum Kind { case note, hunk, same, added, removed }
    struct Row: Equatable { let kind: Kind, old: Int?, new: Int?, text: String }
    let title: String, rows: [Row], cut: Int, added: Int, removed: Int

    /// ponytail: first 5000 rows; page it if anyone reads further than that.
    init(title: String, text: String) {
        var all: [Row] = [], added = 0, removed = 0
        var old = 0, new = 0, oldLeft = 0, newLeft = 0 // the hunk header's counts tell "--- x" the header from a removed "-- x"
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let isDiff = lines.first?.hasPrefix("diff ") == true
        for line in lines {
            if oldLeft > 0 || newLeft > 0 {
                let body = String(line.dropFirst())
                switch line.first {
                case "+": all.append(Row(kind: .added, old: nil, new: new, text: body)); new += 1; newLeft -= 1; added += 1
                case "-": all.append(Row(kind: .removed, old: old, new: nil, text: body)); old += 1; oldLeft -= 1; removed += 1
                case "\\": all.append(Row(kind: .note, old: nil, new: nil, text: line)) // no newline at end of file
                default: all.append(Row(kind: .same, old: old, new: new, text: body)); old += 1; new += 1; oldLeft -= 1; newLeft -= 1
                }
            } else if isDiff, let m = line.wholeMatch(of: #/@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@ ?(.*)/#) {
                old = Int(m.1) ?? 0; oldLeft = m.2.map { Int($0) ?? 0 } ?? 1
                new = Int(m.3) ?? 0; newLeft = m.4.map { Int($0) ?? 0 } ?? 1
                all.append(Row(kind: .hunk, old: nil, new: nil, text: String(m.5)))
            } else if !isDiff || !["diff ", "index ", "--- ", "+++ "].contains(where: line.hasPrefix) {
                all.append(Row(kind: .note, old: nil, new: nil, text: line)) // mode change, rename, binary
            }
        }
        self.title = title
        self.added = added
        self.removed = removed
        rows = Array(all.prefix(5000))
        cut = all.count - rows.count
    }
}

// MARK: - Codex limits

/// Codex writes its usage windows into every session log (~/.codex/sessions/Y/M/D/rollout-*.jsonl).
struct CodexLimits: Equatable {
    struct Window: Equatable { let minutes: Int, percent: Double, resetsAt: Double }
    var windows: [Window]

    /// Windows from the newest log, without those already reset. nil: no Codex log at all.
    /// ponytail: looks in the 7 newest day folders; an older session resumed today is missed.
    static func load(now: Date = Date()) -> CodexLimits? {
        let fm = FileManager.default
        func newest(_ dir: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { Int($0.lastPathComponent) != nil }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        let root = home.appendingPathComponent(".codex/sessions")
        let months: [URL] = newest(root).prefix(2).flatMap(newest)
        let days: [URL] = months.prefix(3).flatMap(newest)
        var logs: [(url: URL, date: Date)] = []
        for day in days.prefix(7) {
            for f in (try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "jsonl" {
                logs.append((f, (try? fm.attributesOfItem(atPath: f.path)[.modificationDate]) as? Date ?? .distantPast))
            }
        }
        logs.sort { $0.date > $1.date }
        if logs.isEmpty { return nil }
        for (log, _) in logs.prefix(3) { // the newest may not have had a reply yet
            for line in tailLines(log.path, bytes: 262_144).reversed() where line.range(of: Data(#""rate_limits""#.utf8)) != nil {
                guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let limits = (json["payload"] as? [String: Any])?["rate_limits"] as? [String: Any] else { continue }
                let windows = ["primary", "secondary"].compactMap { key -> Window? in
                    guard let w = limits[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue,
                          let minutes = (w["window_minutes"] as? NSNumber)?.intValue,
                          let reset = (w["resets_at"] as? NSNumber)?.doubleValue,
                          reset > now.timeIntervalSince1970 else { return nil }
                    return Window(minutes: minutes, percent: used, resetsAt: reset)
                }
                return CodexLimits(windows: windows)
            }
        }
        return CodexLimits(windows: [])
    }
}

// MARK: - Stream mode

/// Hides emails, project names and paths in okiTerm's own UI while sharing the screen.
/// What programs print in the terminal is not touched.
enum StreamMode {
    static let key = "streamMode"
    static var on: Bool { UserDefaults.standard.bool(forKey: key) }
    static func hide(_ text: String, as cover: String = "•••") -> String { on ? cover : text }
}

// MARK: - Split layout

/// Where pane `i` of `n` goes, with a 1pt gap. Stacked = one column. Side by side = one row up to 3
/// panes, a grid from 4 on (a short last row fills the width).
func paneSlot(_ i: Int, of n: Int, stacked: Bool, in size: CGSize) -> CGRect {
    let gap: CGFloat = 1
    let cols = stacked ? 1 : n < 4 ? n : Int(Double(n).squareRoot().rounded(.up))
    let rows = (n + cols - 1) / cols
    let row = i / cols
    let inRow = row == rows - 1 ? n - row * cols : cols
    let w = max((size.width - gap * CGFloat(inRow - 1)) / CGFloat(inRow), 1)
    let h = max((size.height - gap * CGFloat(rows - 1)) / CGFloat(rows), 1)
    return CGRect(x: CGFloat(i % cols) * (w + gap), y: CGFloat(row) * (h + gap), width: w, height: h)
}
