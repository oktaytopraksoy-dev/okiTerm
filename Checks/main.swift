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
// Codex handoff: fullest window at 85%+, its reset time; below 85 nothing; session id must be a UUID
assert(s.nearLimit! == (85, 0))
write("n.json", #"{"session_id":"x; rm -rf ~","rate_limits":{"five_hour":{"used_percentage":90,"resets_at":4102444800},"seven_day":{"used_percentage":86,"resets_at":4102444900}}}"#)
let n = ClaudeStatus.load(home.appendingPathComponent("n.json"))!
assert(n.nearLimit! == (90, 4102444800) && n.sessionId == nil)
// a window whose reset already passed is not near its limit; the other window still counts
write("n.json", #"{"rate_limits":{"five_hour":{"used_percentage":90,"resets_at":5},"seven_day":{"used_percentage":86,"resets_at":4102444900}}}"#)
assert(ClaudeStatus.load(home.appendingPathComponent("n.json"))!.nearLimit! == (86, 4102444900))
write("n.json", #"{"rate_limits":{"five_hour":{"used_percentage":84}}}"#)
assert(ClaudeStatus.load(home.appendingPathComponent("n.json"))!.nearLimit == nil)
// second account: flip between config dirs; email read from each dir's own .claude.json
let main = ClaudeBridge.mainConfigDir, second = ClaudeBridge.secondConfigDir
assert(ClaudeBridge.otherConfigDir(of: main + "/projects/-p/a.jsonl") == second)
assert(ClaudeBridge.otherConfigDir(of: second + "/projects/-p/a.jsonl") == main)
assert(ClaudeBridge.otherConfigDir(of: "/etc/passwd") == nil)
assert(ClaudeBridge.email(configDir: second) == nil)
write(".claude-2/.claude.json", #"{"oauthAccount":{"emailAddress":"b@x"}}"#)
write(".claude.json", #"{"oauthAccount":{"emailAddress":"a@x"}}"#)
assert(ClaudeBridge.email(configDir: second) == "b@x" && ClaudeBridge.email(configDir: main) == "a@x")
// cached by mtime+size: a changed file (here a longer one) is read again
write(".claude.json", #"{"oauthAccount":{"emailAddress":"aa@x"}}"#)
assert(ClaudeBridge.email(configDir: main) == "aa@x")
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

precondition(shellEscape("/a b/Ekran (1)'.png") == "/a\\ b/Ekran\\ \\(1\\)\\'.png")
precondition(shellEscape("x\ry\u{1B}[201~z") == "xy\\[201\\~z") // no Return or paste terminator
print("shellEscape ok")

// TODO.md: add into "## Açık", toggle, remove; other lines untouched
let todoProj = home.appendingPathComponent("todo")
try! fm.createDirectory(at: todoProj, withIntermediateDirectories: true)
try! TodoFile.add("ilk", to: todoProj) // no file yet: creates one
assert(TodoFile.load(todoProj).map(\.text) == ["ilk"])
try! "# x\n\n## Açık\n- [ ] a\n\n## Bitti\n- [x] b\n".write(to: TodoFile.url(todoProj), atomically: true, encoding: .utf8)
try! TodoFile.add("yeni şey", to: todoProj)
var todos = TodoFile.load(todoProj)
assert(todos.map(\.text) == ["a", "yeni şey", "b"] && todos.map(\.done) == [false, false, true], "\(todos)")
try! TodoFile.toggle(todos[0], in: todoProj)
try! TodoFile.toggle(todos[2], in: todoProj)
try! TodoFile.remove(todos[1], in: todoProj)
assert(try! String(contentsOf: TodoFile.url(todoProj), encoding: .utf8) == "# x\n\n## Açık\n- [x] a\n\n## Bitti\n- [ ] b\n")
assert((try? TodoFile.remove(todos[1], in: todoProj)) == nil) // stale line: refused
print("todo ok")

// [Image #N] under a click
assert(imageRef(in: "> see [Image #2] ok", at: 6) == 2)
assert(imageRef(in: "> see [Image #2] ok", at: 15) == 2)
assert(imageRef(in: "> see [Image #2] ok", at: 16) == nil)
assert(imageRef(in: "[Image #1][Image #12]", at: 12) == 12)
assert(imageRef(in: "short", at: 99) == nil)
print("imageRef ok")

// model labels / display-name matching
assert(modelLabel("claude-opus-4-5") == "opus 4.5" && modelLabel("claude-fable-5") == "fable 5")
assert(modelID(displayName: "Opus 5.5") == "claude-opus-5-5")
assert(modelID(displayName: "Claude Fable 5 (1M context)") == "claude-fable-5")
assert(modelID(displayName: "Sonnet 4.6") == "claude-sonnet-4-6")
assert(modelID(displayName: "GPT") == nil)
print("models ok")

// UI language: the setting wins over the system language; scripts get the same language.
UserDefaults.standard.set("en", forKey: Lang.key)
assert(L("ara", "find") == "find" && Lang.locale.identifier == "en")
UserDefaults.standard.set("tr", forKey: Lang.key)
assert(L("ara", "find") == "ara")
UserDefaults.standard.removeObject(forKey: Lang.key)
print("lang ok")

// transcript images: [Image #N] → the image sent with that number, read incrementally
let tx = home.appendingPathComponent("t.jsonl").path
let png1 = Data([1, 2, 3]).base64EncodedString(), png2 = Data([4, 5]).base64EncodedString()
write("t.jsonl", #"{"type":"user","imagePasteIds":[2,3],"message":{"content":[{"type":"text","text":"x"},{"type":"image","source":{"data":"\#(png1)"}},{"type":"image","source":{"data":"\#(png2)"}}]}}"# + "\n")
assert(TranscriptImages.of(tx)[2] == Data([1, 2, 3]) && TranscriptImages.of(tx)[3] == Data([4, 5]) && TranscriptImages.of(tx)[1] == nil)
let h = FileHandle(forWritingAtPath: tx)!; h.seekToEndOfFile()
h.write(Data((#"{"type":"user","imagePasteIds":[1],"message":{"content":[{"type":"image","source":{"data":"\#(png2)"}}]}}"# + "\n").utf8)); h.closeFile()
assert(TranscriptImages.of(tx)[1] == Data([4, 5]) && TranscriptImages.of(tx)[2] == Data([1, 2, 3]))
print("transcriptImages ok")
