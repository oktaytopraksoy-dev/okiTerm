import Combine
import Darwin
import Foundation
import SQLite3

// The coding CLIs okiTerm knows. Each is an AgentCLI: how to start and resume it, which models it
// has, and how to read what it is doing. To support another one, write a type and add it to
// `agentCLIs`; nothing else in the app names a CLI except for features only Claude has
// (accounts, skills, marketplace, hooks). No UI here, so Checks can run it.

struct AgentModel: Codable, Equatable, Identifiable {
    var id: String, label: String
    var efforts: [String] = []
}

/// A session found in a CLI's own files. `status` uses Claude's status line shape, which the panel reads.
struct AgentSession {
    var id: String, created: Date, updated: Date
    var status: ClaudeStatus
    var state: ClaudeState
    /// What the CLI writes to. FSEvents reports a file once it is closed, and Codex and SQLite keep
    /// theirs open, so the tab also looks at this file's date.
    var file = ""
}

protocol AgentCLI {
    /// Also the command typed in the shell.
    var id: String { get }
    var name: String { get }
    /// npm package folders: a CLI run by node shows up as `node …/<package>/cli.js`.
    var packages: [String] { get }
    /// Slash command that shortens the context.
    var compact: String { get }
    /// Files whose changes mean the session moved on.
    var watched: [String] { get }
    func start(model: String?, effort: String?) -> String
    func resume(_ session: String, model: String?) -> String
    /// Blocking, may run the CLI: call off the main thread. `tool` is its full path.
    func models(tool: String, path: String) -> [AgentModel]
    /// Sessions started in `cwd` and touched after `since`.
    func sessions(cwd: String, since: Date) -> [AgentSession]
}

extension AgentCLI {
    var compact: String { "/compact" }
    var watched: [String] { [] }
    func sessions(cwd: String, since: Date) -> [AgentSession] { [] }
}

let agentCLIs: [any AgentCLI] = [ClaudeCLI(), CodexCLI(), OpenCodeCLI(), GeminiCLI(), PiCLI()]
func agentCLI(_ id: String?) -> (any AgentCLI)? { agentCLIs.first { $0.id == id } }

private func flag(_ name: String, _ value: String?) -> String { value.map { " \(name) \(shellEscape($0))" } ?? "" }

/// A status in Claude's JSON shape, from what another CLI recorded.
private func status(model: String?, id: String?, cwd: String, tokens: Double? = nil, size: Double? = nil, cost: Double? = nil) -> ClaudeStatus {
    var json: [String: Any] = ["workspace": ["project_dir": cwd], "cwd": cwd]
    if let model { json["model"] = ["display_name": model, "id": id ?? model] }
    var context: [String: Any] = [:]
    if let tokens { context["total_input_tokens"] = tokens }
    if let size { context["context_window_size"] = size }
    if let tokens, let size, size > 0 { context["used_percentage"] = min(tokens / size * 100, 100) }
    json["context_window"] = context
    if let cost { json["cost"] = ["total_cost_usd": cost] }
    return ClaudeStatus(json: json)
}

private func object(_ line: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: line) as? [String: Any] }
private func number(_ any: Any?) -> Double? { (any as? NSNumber)?.doubleValue }

func modified(_ path: String) -> Date {
    (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date ?? .distantPast
}

/// First line of a JSONL file, parsed once: headers never change.
/// ponytail: unsynchronized cache, main thread only.
private enum Header {
    private static var cache: [String: [String: Any]] = [:]
    static func of(_ path: String) -> [String: Any]? {
        if let hit = cache[path] { return hit }
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let head = try? file.read(upToCount: 1 << 20), let end = head.firstIndex(of: 10),
              let json = object(head[head.startIndex..<end]) else { return nil }
        cache[path] = json
        return json
    }
}

private func files(in dir: URL, since: Date) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "jsonl" && modified($0.path) >= since }
}

// MARK: - Claude Code (status and state come from its status line and hooks, see ClaudeBridge)

struct ClaudeCLI: AgentCLI {
    let id = "claude", name = "Claude", packages = ["claude-code"]
    var watched: [String] { [ClaudeBridge.mainConfigDir + "/projects", ClaudeBridge.secondConfigDir + "/projects"] }

    func start(model: String?, effort: String?) -> String { "claude" + flag("--model", model) + flag("--effort", effort) }
    func resume(_ session: String, model: String?) -> String { "claude --resume \(session)" + flag("--model", model) }

    /// The CLI's own list, as the Agent SDK asks for it: an `initialize` request, no prompt, no tokens.
    func models(tool: String, path: String) -> [AgentModel] {
        let request = #"{"type":"control_request","request_id":"1","request":{"subtype":"initialize"}}"# + "\n"
        let out = runTool(tool, ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                 "--no-session-persistence", "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#],
                          path: path, input: request)
        return Self.parse(out)
    }

    static func parse(_ out: String) -> [AgentModel] {
        for line in out.split(separator: "\n") {
            guard let json = object(Data(line.utf8)), json["type"] as? String == "control_response",
                  let response = (json["response"] as? [String: Any])?["response"] as? [String: Any],
                  let list = response["models"] as? [[String: Any]] else { continue }
            var seen: Set<String> = []
            return list.compactMap { m in
                // "default" and aliases ("opus") resolve to a full ID; keep each model once.
                guard let id = m["resolvedModel"] as? String ?? m["value"] as? String, id != "default",
                      seen.insert(id).inserted else { return nil }
                return AgentModel(id: id, label: modelLabel(id), efforts: m["supportedEffortLevels"] as? [String] ?? [])
            }
        }
        return []
    }

    /// Until the CLI has answered once (or when it is too old to).
    static let fallback = [
        "claude-opus-5-6", "claude-sonnet-5-6", "claude-fable-5-2", "claude-haiku-5-5", "claude-opus-5-5", "claude-sonnet-5-5",
    ].map { AgentModel(id: $0, label: modelLabel($0), efforts: efforts) }
    static let efforts = ["low", "medium", "high", "xhigh", "max"]
}

/// `claude-opus-4-5` → `opus 4.5`; a release date at the end is dropped. Other IDs stay as they are.
func modelLabel(_ id: String) -> String {
    guard id.hasPrefix("claude-") else { return id }
    let parts = id.split(separator: "-").dropFirst().filter { $0.count < 8 || Int($0) == nil }
    return "\(parts.first ?? "") \(parts.dropFirst().joined(separator: "."))"
}

// MARK: - OpenAI Codex (~/.codex/sessions/Y/M/D/rollout-*.jsonl)

struct CodexCLI: AgentCLI {
    let id = "codex", name = "Codex", packages = ["@openai/codex"]
    private var root: URL { home.appendingPathComponent(".codex") }
    var watched: [String] { [root.appendingPathComponent("sessions").path] }

    func start(model: String?, effort: String?) -> String {
        "codex" + flag("-m", model) + flag("-c", effort.map { "model_reasoning_effort=\($0)" })
    }
    func resume(_ session: String, model: String?) -> String { "codex resume \(session)" + flag("-m", model) }

    /// Codex keeps the list it fetched in a file.
    func models(tool: String, path: String) -> [AgentModel] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("models_cache.json")),
              let list = object(data)?["models"] as? [[String: Any]] else { return [] }
        return list.filter { $0["visibility"] as? String == "list" }.compactMap { m in
            guard let id = m["slug"] as? String else { return nil }
            let levels = (m["supported_reasoning_levels"] as? [[String: Any]] ?? []).compactMap { $0["effort"] as? String }
            return AgentModel(id: id, label: id, efforts: levels)
        }
    }

    /// Codex files a session under the day it started, so only days since `since` can hold it,
    /// and a resumed one is found by its fresh modification date in the newest day folders.
    /// ponytail: looks in the 7 newest day folders; resuming an older session shows no data.
    func sessions(cwd: String, since: Date) -> [AgentSession] {
        dayFolders(limit: 7).flatMap { files(in: $0, since: since) }.compactMap { url in
            guard let meta = Header.of(url.path)?["payload"] as? [String: Any], meta["cwd"] as? String == cwd,
                  meta["source"] is String, // a subagent's is an object
                  let id = meta["id"] as? String else { return nil }
            var model: String?, tokens: Double?, size: Double?, state: ClaudeState?
            // The model is written once per turn, before all of its output: a long turn needs a long tail.
            for line in tailLines(url.path, bytes: 1 << 22).reversed() {
                guard let json = object(line), let p = json["payload"] as? [String: Any] else { continue }
                switch (json["type"] as? String, p["type"] as? String) {
                case ("turn_context", _): model = model ?? p["model"] as? String
                case (_, "token_count"):
                    guard tokens == nil, let info = p["info"] as? [String: Any] else { continue }
                    tokens = number((info["last_token_usage"] as? [String: Any])?["total_tokens"])
                    size = number(info["model_context_window"])
                case (_, "task_started"): state = state ?? .working
                case (_, "task_complete"), (_, "turn_aborted"): state = state ?? .yourTurn
                default: continue
                }
                if model != nil, tokens != nil, state != nil { break }
            }
            // No turn mark in the tail: a long turn is running, unless nothing was asked yet.
            let quiet: ClaudeState = model == nil && tokens == nil ? .yourTurn : .working
            return AgentSession(id: id, created: isoDate(meta["timestamp"]), updated: modified(url.path),
                                status: status(model: model, id: model, cwd: cwd, tokens: tokens, size: size), state: state ?? quiet, file: url.path)
        }
    }

    func dayFolders(limit: Int) -> [URL] {
        func newest(_ dir: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { Int($0.lastPathComponent) != nil }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        let months: [URL] = newest(root.appendingPathComponent("sessions")).prefix(2).flatMap(newest)
        return Array(months.prefix(3).flatMap(newest).prefix(limit))
    }
}

// MARK: - opencode (~/.local/share/opencode/opencode.db)

struct OpenCodeCLI: AgentCLI {
    let id = "opencode", name = "opencode", packages = ["opencode-ai"]
    private var dir: String { home.appendingPathComponent(".local/share/opencode").path }
    var watched: [String] { [dir] }

    func start(model: String?, effort: String?) -> String { "opencode" + flag("--model", model) }
    func resume(_ session: String, model: String?) -> String { "opencode --session \(session)" + flag("--model", model) }

    func models(tool: String, path: String) -> [AgentModel] {
        runTool(tool, ["models"], path: path).split(separator: "\n").map(String.init)
            .filter { $0.contains("/") && !$0.contains(" ") }
            .map { AgentModel(id: $0, label: $0.split(separator: "/").dropFirst().joined(separator: "/")) }
    }

    func sessions(cwd: String, since: Date) -> [AgentSession] {
        var db: OpaquePointer?
        guard FileManager.default.fileExists(atPath: dir + "/opencode.db"),
              sqlite3_open_v2(dir + "/opencode.db", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return [] }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 100)
        let sql = """
            select s.id, s.time_created, s.time_updated, s.cost,
                   (select data from message where session_id = s.id order by time_created desc, id desc limit 1)
            from session s where s.directory = ? and s.parent_id is null and s.time_updated >= ?
            """
        var q: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &q, nil) == SQLITE_OK else { return [] } // another schema version
        defer { sqlite3_finalize(q) }
        sqlite3_bind_text(q, 1, cwd, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) // SQLITE_TRANSIENT
        sqlite3_bind_int64(q, 2, Int64(since.timeIntervalSince1970 * 1000))
        func text(_ i: Int32) -> String? { sqlite3_column_text(q, i).map { String(cString: $0) } }
        func date(_ i: Int32) -> Date { Date(timeIntervalSince1970: Double(sqlite3_column_int64(q, i)) / 1000) }
        var out: [AgentSession] = []
        while sqlite3_step(q) == SQLITE_ROW {
            guard let id = text(0) else { continue }
            let last = text(4).flatMap { object(Data($0.utf8)) } ?? [:]
            let asked = last["model"] as? [String: Any] ?? last // user messages nest it
            let model = asked["modelID"] as? String
            let full = (asked["providerID"] as? String).flatMap { p in model.map { "\(p)/\($0)" } }
            let t = last["tokens"] as? [String: Any], cache = t?["cache"] as? [String: Any]
            let used = [t?["input"], t?["output"], t?["reasoning"], cache?["read"], cache?["write"]].compactMap(number).reduce(0, +)
            // A finished answer ends the turn, except one that only called tools.
            let done = last.isEmpty || (last["role"] as? String == "assistant"
                && (last["time"] as? [String: Any])?["completed"] != nil && last["finish"] as? String != "tool-calls")
            out.append(AgentSession(id: id, created: date(1), updated: date(2),
                                    status: status(model: model, id: full, cwd: cwd, tokens: used > 0 ? used : nil, cost: sqlite3_column_double(q, 3)),
                                    state: done ? .yourTurn : .working, file: dir + "/opencode.db-wal"))
        }
        return out
    }
}

// MARK: - Gemini CLI (~/.gemini/tmp/<project>/chats/session-*.jsonl)

struct GeminiCLI: AgentCLI {
    let id = "gemini", name = "Gemini", packages = ["@google/gemini-cli"], compact = "/compress"
    private var root: URL { home.appendingPathComponent(".gemini") }
    var watched: [String] { [root.appendingPathComponent("tmp").path] }

    func start(model: String?, effort: String?) -> String { "gemini" + flag("--model", model) }
    func resume(_ session: String, model: String?) -> String { "gemini --resume \(session)" + flag("--model", model) }

    /// Gemini has no list command; these aliases always point at its current models.
    func models(tool: String, path: String) -> [AgentModel] {
        ["auto", "pro", "flash", "flash-lite"].map { AgentModel(id: $0, label: $0) }
    }

    func sessions(cwd: String, since: Date) -> [AgentSession] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("projects.json")),
              let folder = (object(data)?["projects"] as? [String: String])?[cwd], !folder.contains("/") else { return [] }
        return files(in: root.appendingPathComponent("tmp/\(folder)/chats"), since: since).compactMap { url in
            guard let head = Header.of(url.path), let id = head["sessionId"] as? String, head["kind"] as? String != "subagent" else { return nil }
            var state: ClaudeState?, model: String?, tokens: Double?
            for json in tailLines(url.path, bytes: 262_144).reversed().lazy.compactMap(object) {
                guard let type = json["type"] as? String else { continue } // $set, $patch…
                if state == nil {
                    let calls = json["toolCalls"] as? [Any] ?? []
                    state = type == "user" || (type == "gemini" && !calls.isEmpty) ? .working : .yourTurn
                }
                if type == "gemini" {
                    model = json["model"] as? String
                    tokens = number((json["tokens"] as? [String: Any])?["total"])
                    break
                }
            }
            return AgentSession(id: id, created: isoDate(head["startTime"]), updated: modified(url.path),
                                status: status(model: model, id: model, cwd: cwd, tokens: tokens), state: state ?? .yourTurn, file: url.path)
        }
    }
}

// MARK: - pi (~/.pi/agent/sessions/--<path>--/<time>_<id>.jsonl)

struct PiCLI: AgentCLI {
    let id = "pi", name = "pi", packages = ["pi-coding-agent"]
    private var root: URL { home.appendingPathComponent(".pi/agent/sessions") }
    var watched: [String] { [root.path] }

    func start(model: String?, effort: String?) -> String { "pi" + flag("--model", model) + flag("--thinking", effort) }
    func resume(_ session: String, model: String?) -> String { "pi --session \(session)" + flag("--model", model) }

    func models(tool: String, path: String) -> [AgentModel] { Self.parse(runTool(tool, ["--list-models"], path: path)) }

    /// A table: provider, model, context, max-out, thinking, images.
    static func parse(_ out: String) -> [AgentModel] {
        out.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
            .filter { $0.count == 6 && $0[0] != "provider" }
            .map { AgentModel(id: "\($0[0])/\($0[1])", label: $0[1], efforts: $0[4] == "yes" ? ["low", "medium", "high", "xhigh", "max"] : []) }
    }

    /// ponytail: reads the whole file to add up the cost; keep running sums if sessions reach many MB.
    func sessions(cwd: String, since: Date) -> [AgentSession] {
        let folder = "--" + cwd.drop { $0 == "/" }.replacingOccurrences(of: "[/\\\\:]", with: "-", options: .regularExpression) + "--"
        return files(in: root.appendingPathComponent(folder), since: since).compactMap { url in
            guard let head = Header.of(url.path), let id = head["id"] as? String, head["cwd"] as? String == cwd else { return nil }
            var state = ClaudeState.yourTurn, model: String?, full: String?, tokens: Double?, cost = 0.0
            for json in tailLines(url.path, bytes: .max).lazy.compactMap(object) {
                let m = json["message"] as? [String: Any]
                let usage = (m ?? json)["usage"] as? [String: Any]
                cost += number((usage?["cost"] as? [String: Any])?["total"]) ?? 0
                switch m?["role"] as? String {
                case "user", "toolResult": state = .working
                case "assistant":
                    state = ["toolUse", "pending"].contains(m?["stopReason"] as? String) ? .working : .yourTurn
                    model = m?["model"] as? String
                    full = (m?["provider"] as? String).flatMap { p in model.map { "\(p)/\($0)" } }
                    tokens = number(usage?["totalTokens"]) ?? tokens
                default: break
                }
            }
            return AgentSession(id: id, created: isoDate(head["timestamp"]), updated: modified(url.path),
                                status: status(model: model, id: full, cwd: cwd, tokens: tokens, cost: cost), state: state, file: url.path)
        }
    }
}

// MARK: - Which session belongs to a tab

/// The session a tab's CLI is in. `bound` is the one it had; `taken` are other tabs' sessions.
/// With another tab running the same CLI in the same folder a tab keeps its session: the files
/// don't say which process wrote them. Alone, it follows to a newer one (`/new`).
func pickSession(_ all: [AgentSession], bound: String?, taken: Set<String>, shared: Bool) -> AgentSession? {
    let mine = all.first { $0.id == bound }
    if shared, let mine { return mine }
    let newest = all.filter { !taken.contains($0.id) }.max { $0.created < $1.created }
    guard let mine else { return newest }
    return newest.map { $0.created > mine.created ? $0 : mine } ?? mine
}

// MARK: - Which CLI is a process

/// The CLI a process is: by its program name, or by the script when node, bun or deno runs it
/// (npm installs). Not by "contains claude": a folder of that name is no CLI.
func agentCLI(executable: String, args: [String]) -> (any AgentCLI)? {
    func name(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".exe") || last.hasSuffix(".js") ? (last as NSString).deletingPathExtension : last // npm's bin/claude.exe
    }
    // Claude's native install: ~/.local/share/claude/versions/2.1.0
    if executable.contains("/claude/versions/") { return agentCLI("claude") }
    if let hit = agentCLI(name(executable)) { return hit }
    guard ["node", "bun", "deno"].contains(where: name(executable).hasPrefix) else { return nil }
    if let title = args.first, let hit = agentCLI(name(title)) { return hit } // process.title replaces argv
    guard let script = args.dropFirst().first(where: { !$0.hasPrefix("-") }) else { return nil }
    return agentCLI(name(script)) ?? agentCLIs.first { $0.packages.contains { script.contains("/\($0)/") } }
}

func agentCLI(of pid: pid_t) -> (any AgentCLI)? {
    var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
    return agentCLI(executable: String(cString: buf), args: arguments(of: pid))
}

/// argv of a process of ours. KERN_PROCARGS2: argc, the executable path, zeros, then the arguments.
func arguments(of pid: pid_t) -> [String] {
    var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
    var raw = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &raw, &size, nil, 0) == 0, size > 4 else { return [] }
    let argc = Int(raw.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
    var i = 4
    while i < size, raw[i] != 0 { i += 1 }
    while i < size, raw[i] == 0 { i += 1 }
    return raw[i..<size].split(separator: 0, maxSplits: argc, omittingEmptySubsequences: false)
        .prefix(argc).map { String(decoding: $0, as: UTF8.self) }
}

func startTime(of pid: pid_t) -> Date? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
}

private func isoDate(_ any: Any?) -> Date {
    (any as? String).flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) } ?? .distantPast
}

// MARK: - Installed CLIs and their models

/// Runs a program and returns its output, "" on failure. Output goes through a file, not a pipe: a
/// background job started by someone's shell profile would hold a pipe open forever.
func runTool(_ tool: String, _ args: [String], path: String? = nil, cwd: String? = nil, input: String = "", timeout: TimeInterval = 20) -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("okiterm-" + UUID().uuidString)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let inFile = dir.appendingPathComponent("in"), outFile = dir.appendingPathComponent("out")
    guard (try? Data(input.utf8).write(to: inFile)) != nil, (try? Data().write(to: outFile)) != nil,
          let stdin = try? FileHandle(forReadingFrom: inFile), let stdout = try? FileHandle(forWritingTo: outFile) else { return "" }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.currentDirectoryURL = cwd.map { URL(fileURLWithPath: $0) } ?? dir // an empty folder: no project settings, no trust question
    if let path { p.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { $1 } }
    p.standardInput = stdin
    p.standardOutput = stdout
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let pid = p.processIdentifier
    let killer = DispatchWorkItem { kill(getpgid(pid) == pid ? -pid : pid, SIGKILL) } // with its children; interactive shells ignore SIGTERM
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    p.waitUntilExit()
    killer.cancel()
    return (try? String(contentsOf: outFile, encoding: .utf8)) ?? ""
}

/// Where the user's shell finds the CLIs, and its PATH. An app opened from Finder has a bare PATH, and
/// nvm/fnm/npm prefixes are often set in .zshrc only, so this asks a login *and* interactive shell.
struct ShellTools: Equatable {
    var path = "", tools: [String: String] = [:]

    static func find(shell: String) -> ShellTools {
        let ask = agentCLIs.map { "command -v \($0.id)" } + ["echo oki-path", "/usr/bin/printenv PATH"]
        return parse(runTool(shell, ["-l", "-i", "-c", ask.joined(separator: "; ")]))
    }

    /// One line per CLI found (its path, or its alias), then a marker and PATH.
    static func parse(_ out: String) -> ShellTools {
        let lines = out.split(separator: "\n").map(String.init)
        guard let mark = lines.lastIndex(of: "oki-path"), mark + 1 < lines.count else { return ShellTools() }
        var found = ShellTools(path: lines[mark + 1])
        for cli in agentCLIs {
            if let line = lines[..<mark].last(where: { $0.hasPrefix("/") && ($0 as NSString).lastPathComponent == cli.id }) {
                found.tools[cli.id] = line
            } else if lines[..<mark].contains(where: { $0 == cli.id || $0.hasPrefix("alias \(cli.id)=") }) { // function or alias: look in PATH
                let dirs = found.path.split(separator: ":").map { "\($0)/\(cli.id)" }
                found.tools[cli.id] = dirs.first { FileManager.default.isExecutableFile(atPath: $0) }
            }
        }
        return found
    }
}

/// What is installed and which models each CLI offers; refreshed on launch, kept for the next one.
@MainActor
final class AgentCatalog: ObservableObject {
    static let shared = AgentCatalog()
    @Published private(set) var shell = ShellTools()
    @Published private(set) var models: [String: [AgentModel]]
    @Published private(set) var loaded = false

    private init() {
        models = UserDefaults.standard.data(forKey: "agentModels").flatMap { try? JSONDecoder().decode([String: [AgentModel]].self, from: $0) } ?? [:]
        if models["claude"]?.isEmpty != false { models["claude"] = ClaudeCLI.fallback }
    }

    /// Until the shell has answered every CLI counts as there, so nothing flickers away on launch.
    func has(_ id: String) -> Bool { !loaded || shell.tools[id] != nil }
    var installed: [any AgentCLI] { agentCLIs.filter { shell.tools[$0.id] != nil } }

    func refresh() {
        let shellPath = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        Task {
            let found = await Task.detached { ShellTools.find(shell: shellPath) }.value
            guard !found.path.isEmpty else { return } // a profile that never returns: keep the defaults
            shell = found
            loaded = true
            for (id, tool) in found.tools {
                let list = await Task.detached { agentCLI(id)?.models(tool: tool, path: found.path) ?? [] }.value
                if !list.isEmpty, list != models[id] { models[id] = list }
            }
            if let data = try? JSONEncoder().encode(models) { UserDefaults.standard.set(data, forKey: "agentModels") }
        }
    }
}
