// Self-check for ClaudeBridge + Skills, in a throwaway $HOME. Run: Checks/run.sh (build.sh runs it).
import Foundation

let fm = FileManager.default
func write(_ path: String, _ text: String) {
    let url = home.appendingPathComponent(path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8)
}
func skill(_ dir: String, _ name: String) { write("\(dir)/\(name)/SKILL.md", "---\nname: \(name)\ndescription: test\n---\n") }

// Fake home: a library skill, an extra library from libraries.txt, one installed plugin, one marketplace.
skill(".okiterm/skills", "alpha")
skill("lib2", "beta")
write(".okiterm/libraries.txt", "# comment\n~/lib2\n")
write(".claude/plugins/installed_plugins.json", #"{"plugins":{"caveman@caveman":[{"scope":"user","installPath":"\#(home.path)/pl/caveman"}]}}"#)
skill("pl/caveman/skills", "caveman")
write(".claude/settings.json", #"{"enabledPlugins":{"caveman@caveman":true}}"#)
write(".claude/plugins/known_marketplaces.json", #"{"m":{"installLocation":"\#(home.path)/mk"}}"#)
write("mk/.claude-plugin/marketplace.json", #"{"plugins":[{"name":"zeta","description":"has skill in text"},{"name":"skill-creator","description":"x"}]}"#)
let proj = home.appendingPathComponent("proj")
try! fm.createDirectory(at: proj.appendingPathComponent(".git"), withIntermediateDirectories: true)
try! fm.createDirectory(at: proj.appendingPathComponent("sub"), withIntermediateDirectories: true)

// root detection
assert(projectRoot(proj.path + "/sub").path == proj.path)
// cwd of self
assert(cwd(of: getpid()) == fm.currentDirectoryPath)
// frontmatter
let meta = Skills.frontmatter("---\nname: zod-reference\ndescription: \"Zod: schemas\"\n---\nbody")
assert(meta["name"] == "zod-reference" && meta["description"] == "Zod: schemas")
// libraries: ~/.okiterm/skills + libraries.txt
let lib = Skills.available(for: proj)
assert(lib.map(\.name) == ["alpha", "beta"], "\(lib.map(\.name))")
// add / disable / enable
try! Skills.add(lib[0], to: proj)
var p = Skills.project(proj); assert(p.count == 1 && p[0].enabled)
try! Skills.setEnabled(p[0], false, project: proj)
p = Skills.project(proj); assert(p.count == 1 && !p[0].enabled && p[0].url.path.contains("skills-disabled"))
assert(!Skills.available(for: proj).contains { $0.url.lastPathComponent == p[0].url.lastPathComponent })
try! Skills.setEnabled(p[0], true, project: proj)
assert(Skills.project(proj)[0].enabled)
// lenient status
write("s.json", #"{"context_window":{"used_percentage":null,"total_input_tokens":"weird"},"rate_limits":{"seven_day":{"used_percentage":85}}}"#)
let s = ClaudeStatus.load(home.appendingPathComponent("s.json"))!
assert(s.contextPercent == nil && s.contextTokens == nil && s.week == 85)
// marketplace: name matches before description matches
let all = Market.all()
assert(all.count == 2, "market \(all.count)")
assert(Market.search(all, "skill").map(\.name) == ["skill-creator", "zeta"])
// plugins: enabled globally, skills from the conventional folder; per-project toggle wins
var plugin = Skills.plugins(for: proj).first!
assert(plugin.name == "caveman" && plugin.enabled && plugin.skills == ["caveman"])
try! Skills.setPlugin(plugin, enabled: false, project: proj)
plugin = Skills.plugins(for: proj).first!
assert(!plugin.enabled)
// stale state cleanup keeps last.json only
write(".okiterm/state/old.json", "{}"); write(".okiterm/state/last.json", "{}")
ClaudeBridge.install()
assert(try! fm.contentsOfDirectory(atPath: ClaudeBridge.stateDir.path) == ["last.json"])
print("checks ok")
