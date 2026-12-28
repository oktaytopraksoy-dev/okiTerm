import AppKit
import Foundation

/// A skill folder (`<name>/SKILL.md`) with its frontmatter.
struct Skill: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let name: String
    let description: String
    let enabled: Bool
}

/// Skills of one project, managed as plain folders:
/// - on:  `<project>/.claude/skills/<name>`          (what Claude Code loads)
/// - off: `<project>/.claude/skills-disabled/<name>` (ignored by Claude Code, easy to turn back on)
/// Claude Code may only pick up changes in a new session (or after /clear).
enum Skills {
    /// Where "add skill" looks for skills to copy in: ~/.okiterm/skills, plus one folder per line
    /// of ~/.okiterm/libraries.txt (`~` allowed, `#` comments).
    static var libraries: [URL] {
        let extra = (try? String(contentsOf: ClaudeBridge.dir.appendingPathComponent("libraries.txt"), encoding: .utf8)) ?? ""
        return [ClaudeBridge.dir.appendingPathComponent("skills")] + extra.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { $0 == "~" || $0.hasPrefix("~/") ? home.appendingPathComponent(String($0.dropFirst(2))) : URL(fileURLWithPath: $0) }
    }

    static func onDir(_ project: URL) -> URL { project.appendingPathComponent(".claude/skills") }
    static func offDir(_ project: URL) -> URL { project.appendingPathComponent(".claude/skills-disabled") }

    static func project(_ project: URL) -> [Skill] {
        (scan(onDir(project), enabled: true) + scan(offDir(project), enabled: false))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Library skills, minus the ones the project already has (on or off).
    static func available(for project: URL) -> [Skill] {
        let have = Set(Self.project(project).map(\.url.lastPathComponent))
        var seen = Set<String>()
        return libraries.flatMap { scan($0, enabled: true) }
            .filter { !have.contains($0.url.lastPathComponent) && seen.insert($0.url.lastPathComponent).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func setEnabled(_ skill: Skill, _ on: Bool, project: URL) throws {
        let target = (on ? onDir(project) : offDir(project)).appendingPathComponent(skill.url.lastPathComponent)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: skill.url, to: target)
    }

    static func add(_ skill: Skill, to project: URL) throws {
        let dir = onDir(project)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: skill.url, to: dir.appendingPathComponent(skill.url.lastPathComponent))
    }

    /// Moves to the macOS Trash (recoverable), never deletes outright.
    static func trash(_ skill: Skill) throws {
        try FileManager.default.trashItem(at: skill.url, resultingItemURL: nil)
    }

    // MARK: User-level skills (read-only: some are synced from claude.ai and managed there)

    static func user() -> [Skill] {
        let root = home.appendingPathComponent(".claude/skills")
        let synced = root.appendingPathComponent("synced")
        let buckets = (try? FileManager.default.contentsOfDirectory(at: synced, includingPropertiesForKeys: nil)) ?? []
        return (scan(root, enabled: true) + buckets.flatMap { scan($0, enabled: true) })
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Plugins (toggled per project in <project>/.claude/settings.local.json)

    struct Plugin: Identifiable, Hashable {
        let id: String // "caveman@caveman", the key Claude Code uses in enabledPlugins
        var name: String { String(id.split(separator: "@").first ?? Substring(id)) }
        let skills: [String]
        let enabled: Bool
    }

    static func plugins(for project: URL) -> [Plugin] {
        guard let installed = json(home.appendingPathComponent(".claude/plugins/installed_plugins.json"))?["plugins"]
            as? [String: [[String: Any]]] else { return [] }
        let global = json(home.appendingPathComponent(".claude/settings.json"))?["enabledPlugins"] as? [String: Bool] ?? [:]
        let local = json(localSettings(project))?["enabledPlugins"] as? [String: Bool] ?? [:]
        let shared = json(project.appendingPathComponent(".claude/settings.json"))?["enabledPlugins"]
            as? [String: Bool] ?? [:]

        return installed.compactMap { id, installs in
            // User-scope installs apply everywhere; project/local ones only to their own project.
            let install = installs.first { e in
                (e["scope"] as? String ?? "user") == "user" || (e["projectPath"] as? String).map { $0 == project.path } ?? false
            }
            guard let path = install?["installPath"] as? String else { return nil }
            let root = URL(fileURLWithPath: path)
            // Skills come from the manifest's "skills" paths, else the conventional skills/ folder.
            let manifest = json(root.appendingPathComponent(".claude-plugin/plugin.json"))
            let dirs = (manifest?["skills"] as? [String])?.map { root.appendingPathComponent($0) }
            let skills = dirs?.compactMap { dir in
                scan(dir.deletingLastPathComponent(), enabled: true)
                    .first { $0.url.lastPathComponent == dir.lastPathComponent }
            } ?? scan(root.appendingPathComponent("skills"), enabled: true)
            return Plugin(id: id, skills: skills.map(\.name).sorted(), enabled: local[id] ?? shared[id] ?? global[id] ?? false)
        }
        .sorted { $0.id < $1.id }
    }

    static func setPlugin(_ plugin: Plugin, enabled: Bool, project: URL) throws {
        let url = localSettings(project)
        var settings = json(url) ?? [:]
        var plugins = settings["enabledPlugins"] as? [String: Bool] ?? [:]
        plugins[plugin.id] = enabled
        settings["enabledPlugins"] = plugins
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }

    private static func localSettings(_ project: URL) -> URL {
        project.appendingPathComponent(".claude/settings.local.json")
    }

    private static func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func scan(_ dir: URL, enabled: Bool) -> [Skill] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return items.compactMap { folder in
            guard let text = try? String(contentsOf: folder.appendingPathComponent("SKILL.md"), encoding: .utf8)
            else { return nil }
            let meta = frontmatter(text)
            return Skill(
                url: folder,
                name: meta["name"] ?? folder.lastPathComponent,
                description: meta["description"] ?? "",
                enabled: enabled
            )
        }
    }

    /// `key: value` lines between the leading `---` fences. Enough for name/description.
    static func frontmatter(_ text: String) -> [String: String] {
        let lines = text.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var out: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.first == "\"", value.last == "\"" { value = String(value.dropFirst().dropLast()) }
            out[key] = value
        }
        return out
    }
}

/// Working directory of a process (the tab's foreground process: shell or claude).
func cwd(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    return withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
        String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
    }
}

/// Files that mark a project root. Not `.claude`: container folders (~/Desktop) have one too,
/// which made every subfolder look like one big "Desktop" project.
private let projectMarkers = [".git", "package.json", "Package.swift", "pyproject.toml", "Cargo.toml", "go.mod"]

/// Nearest folder at or above `path` (below ~) with a project marker or an .xcodeproj;
/// else `path` itself, so a plain folder is its own "project".
func projectRoot(_ path: String) -> URL {
    let fm = FileManager.default
    var url = URL(fileURLWithPath: path)
    while url.path != "/" && url.path != home.path {
        let names = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        if names.contains(where: { projectMarkers.contains($0) || $0.hasSuffix(".xcodeproj") }) { return url }
        url.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: path)
}

// MARK: - Marketplace (skill finder)

/// A plugin listed in one of the user's known marketplaces (~/.claude/plugins/known_marketplaces.json).
struct MarketPlugin: Identifiable, Hashable {
    var id: String { "\(name)@\(marketplace)" } // what `claude plugin install` takes
    let name: String
    let marketplace: String
    let description: String
    let category: String
}

enum Market {
    static func all() -> [MarketPlugin] {
        let plugins = home.appendingPathComponent(".claude/plugins")
        guard let data = try? Data(contentsOf: plugins.appendingPathComponent("known_marketplaces.json")),
              let known = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        else { return [] }
        return known.flatMap { market, info -> [MarketPlugin] in
            let dir = (info["installLocation"] as? String).map { URL(fileURLWithPath: $0) }
                ?? plugins.appendingPathComponent("marketplaces/\(market)")
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(".claude-plugin/marketplace.json")),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let plugins = json["plugins"] as? [[String: Any]]
            else { return [] }
            return plugins.compactMap { p in
                guard let name = p["name"] as? String else { return nil }
                return MarketPlugin(name: name, marketplace: market,
                                    description: p["description"] as? String ?? "",
                                    category: p["category"] as? String ?? "")
            }
        }
        .sorted { $0.name < $1.name }
    }

    /// Name matches first, then description matches.
    static func search(_ all: [MarketPlugin], _ query: String) -> [MarketPlugin] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.name.lowercased().contains(q) }
            + all.filter { !$0.name.lowercased().contains(q) && $0.description.lowercased().contains(q) }
    }

    /// Runs `claude plugin install <id> --scope project` in the project folder.
    /// `claude` and `path` come from the user's interactive shell: npm/nvm installs aren't on zsh -l's PATH.
    static func install(_ plugin: MarketPlugin, project: URL, claude: String?, path: String, done: @escaping @Sendable (Bool, String) -> Void) {
        guard let claude else { return done(false, L("claude bulunamadı", "claude not found")) }
        // Never starts with "-" or holds anything but plain plugin-id characters.
        guard plugin.id.range(of: #"^[A-Za-z0-9._@][A-Za-z0-9._@-]*$"#, options: .regularExpression) != nil else {
            return done(false, L("geçersiz plugin adı", "invalid plugin name"))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["plugin", "install", plugin.id, "--scope", "project"]
        process.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { $1 } // npm's claude needs node
        process.currentDirectoryURL = project
        process.standardInput = FileHandle.nullDevice // never hang on a prompt
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        do { try process.run() } catch { return done(false, error.localizedDescription) }
        DispatchQueue.global().async {
            // Read while it runs: with more than 64 KB of output a full pipe would stop claude before it exits.
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            process.waitUntilExit()
            let last = text.split(separator: "\n").last.map(String.init) ?? ""
            DispatchQueue.main.async { done(process.terminationStatus == 0, last) }
        }
    }
}
