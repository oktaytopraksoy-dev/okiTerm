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

// Claude's model list, as `claude -p` answers an initialize request; aliases and "default" fold into full IDs
assert(modelLabel("claude-opus-4-5") == "opus 4.5" && modelLabel("claude-haiku-4-5-20251001") == "haiku 4.5" && modelLabel("gpt-6-astra") == "gpt-6-astra")
let listed = ClaudeCLI.parse(#"{"type":"system"}"# + "\n" + #"{"type":"control_response","response":{"response":{"models":[{"value":"default","resolvedModel":"claude-opus-5-6","supportedEffortLevels":["low","max"]},{"value":"opus","resolvedModel":"claude-opus-5-6"},{"value":"claude-haiku-4-5-20251001"}]}}}"# + "\n")
assert(listed == [AgentModel(id: "claude-opus-5-6", label: "opus 5.6", efforts: ["low", "max"]), AgentModel(id: "claude-haiku-4-5-20251001", label: "haiku 4.5")], "\(listed)")
assert(ClaudeCLI.parse("error: unknown option") == [])
assert(PiCLI.parse("provider  model  context  max-out  thinking  images\nopenai    gpt-x  400K     128K     yes       no\n").map(\.id) == ["openai/gpt-x"])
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

// session state from hook events
func event(_ json: String) -> ClaudeEvent {
    let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
    return try! d.decode(ClaudeEvent.self, from: Data(json.utf8))
}
assert(ClaudeState.none.after(event(#"{"hook_event_name":"UserPromptSubmit"}"#)) == .working)
assert(ClaudeState.working.after(event(#"{"hook_event_name":"Notification","notification_type":"permission_prompt"}"#)) == .needsYou)
assert(ClaudeState.needsYou.after(event(#"{"hook_event_name":"PostToolUse","agent_id":"a1"}"#)) == .needsYou) // a subagent's tool
assert(ClaudeState.needsYou.after(event(#"{"hook_event_name":"PostToolUse"}"#)) == .working)
assert(ClaudeState.working.after(event(#"{"hook_event_name":"Stop"}"#)) == .yourTurn)
// the real hook script: nothing printed, one file per event, taken once
let tab = UUID()
func runHook(_ json: String) -> String {
    let p = Process(), i = Pipe(), o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = [ClaudeBridge.dir.appendingPathComponent("hook.sh").path]
    p.environment = ["HOME": home.path, "PATH": "/bin:/usr/bin", "OKITERM_TAB": tab.uuidString]
    p.standardInput = i; p.standardOutput = o
    try! p.run(); i.fileHandleForWriting.write(Data(json.utf8)); i.fileHandleForWriting.closeFile(); p.waitUntilExit()
    return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}
assert(runHook(#"{"hook_event_name":"UserPromptSubmit"}"#) == "" && runHook(#"{"hook_event_name":"Stop"}"#) == "")
assert(ClaudeEvent.take(UUID()).isEmpty)
assert(ClaudeEvent.take(tab).map(\.hookEventName) == ["UserPromptSubmit", "Stop"] && ClaudeEvent.take(tab).isEmpty)
// esc: only an interruption newer than the current state counts
write("i.jsonl", #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]},"timestamp":"2026-12-22T12:00:00.500Z"}"# + "\n")
let cut = ISO8601DateFormatter().date(from: "2026-12-22T12:00:00Z")!
assert(interrupted(home.path + "/i.jsonl", since: cut) && !interrupted(home.path + "/i.jsonl", since: cut + 1))
print("state ok")

// resume: right account, only while the transcript exists, model escaped
let sid = "6945871d-be29-4576-9c94-8e007a939dcf"
let old = SavedTab.Resume(transcript: second + "/projects/-p/\(sid).jsonl", model: "claude-opus-5-6[1m]")
assert(old.command == nil)
write(".claude-2/projects/-p/\(sid).jsonl", "{}\n")
assert(old.command == "CLAUDE_CONFIG_DIR=\(shellEscape(second)) claude --resume \(sid) --model claude-opus-5-6\\[1m\\]", old.command!)
write(".claude/projects/-p/\(sid).jsonl", "{}\n")
assert(SavedTab.Resume(transcript: main + "/projects/-p/\(sid).jsonl", model: nil).command == "claude --resume \(sid)")
print("resume ok")

// subagents: running ones with their last tool, finished ones counted
let sub = ".claude/projects/-p/\(sid)/subagents/agent-"
write(sub + "a.meta.json", #"{"agentType":"Explore","description":"look","finished":true}"#)
write(sub + "b.meta.json", #"{"agentType":"Plan","description":"think"}"#)
write(sub + "b.jsonl", #"{"message":{"content":[{"type":"tool_use","name":"Read"}]}}"# + "\n" + #"{"message":{"content":"x"}}"# + "\n")
let agents = Subagent.scan(transcript: main + "/projects/-p/\(sid).jsonl")
assert(agents.finished == 1 && agents.running.map(\.type) == ["Plan"] && agents.running[0].tool == "Read", "\(agents)")
assert(Subagent.scan(transcript: main + "/projects/-p/\(sid).jsonl", now: Date() + 700).running.isEmpty)
print("subagents ok")

// git, against a real repository
let g = GitStatus.parse("## main...origin/main [ahead 1]\0 M a b.txt\0R  new\0old\0?? x/\0")
assert(g.branch == "main...origin/main [ahead 1]" && g.files.map(\.path) == ["a b.txt", "new", "x/"], "\(g)")
let repo = home.appendingPathComponent("repo")
write("repo/sub/ç d.txt", "one\n")
let sh = Process(); sh.executableURL = URL(fileURLWithPath: "/bin/sh"); sh.currentDirectoryURL = repo
sh.arguments = ["-c", "git init -q && git add . && git -c user.name=t -c user.email=t@t commit -qm x && echo two >> 'sub/ç d.txt' && echo new > n.txt && mkdir u && echo z > u/z"]
try! sh.run(); sh.waitUntilExit(); assert(sh.terminationStatus == 0)
let sub2 = repo.appendingPathComponent("sub") // project folder below the repo root
let st = GitStatus.load(sub2)!
assert(st.files.map(\.path) == ["sub/ç d.txt", "n.txt", "u/"], "\(st)")
assert(GitStatus.diff(st.files[0], in: sub2).contains("\n+two"))
assert(GitStatus.diff(st.files[1], in: sub2).contains("\n+new"))
assert(GitStatus.diff(st.files[2], in: sub2) == "u/z\n")
assert(GitStatus.load(todoProj) == nil)
print("git ok")

// Codex limits: newest log, windows already reset dropped
assert(CodexLimits.load() == nil)
write(".codex/sessions/2026/09/16/rollout-a.jsonl", #"{"payload":{"rate_limits":{"primary":{"used_percent":6.0,"window_minutes":300,"resets_at":5},"secondary":{"used_percent":1.5,"window_minutes":10080,"resets_at":4102444800}}}}"# + "\n")
assert(CodexLimits.load() == CodexLimits(windows: [.init(minutes: 10080, percent: 1.5, resetsAt: 4102444800)]))
print("codex ok")

// Split layout: 2 side by side, 2 stacked, 5 = 3 + 2
let area = CGSize(width: 101, height: 101)
assert(paneSlot(1, of: 2, stacked: false, in: area) == CGRect(x: 51, y: 0, width: 50, height: 101))
assert(paneSlot(1, of: 2, stacked: true, in: area) == CGRect(x: 0, y: 51, width: 101, height: 50))
assert(paneSlot(3, of: 4, stacked: false, in: area) == CGRect(x: 51, y: 51, width: 50, height: 50))
assert(paneSlot(4, of: 5, stacked: false, in: area) == CGRect(x: 51, y: 51, width: 50, height: 50))
print("panes ok")

// Diff rows: line numbers, a removed "-- x" is no header, one-line hunk counts
let d1 = Diff(title: "f", text: "diff --git a/f b/f\nindex 1..2 100644\n--- a/f\n+++ b/f\n@@ -3,2 +3,2 @@ func x\n a\n--- x\n+b\n@@ -9 +9 @@\n-c\n\\ No newline at end of file\n+d\n")
assert(d1.added == 2 && d1.removed == 2 && d1.cut == 0, "\(d1)")
assert(d1.rows.map(\.kind) == [.hunk, .same, .removed, .added, .hunk, .removed, .note, .added], "\(d1.rows)")
assert(d1.rows[2] == .init(kind: .removed, old: 4, new: nil, text: "-- x") && d1.rows[3].new == 4 && d1.rows[7].new == 9)
let real = Diff(title: "", text: GitStatus.diff(st.files[0], in: sub2))
assert(real.added == 1 && real.removed == 0 && real.rows.last?.text == "two", "\(real)")
assert(Diff(title: "", text: "u/z\n").rows == [.init(kind: .note, old: nil, new: nil, text: "u/z")])
print("diff ok")

// Which CLI a process is: native, npm (old cli.js, new .exe, shim), and no false hits
func cli(_ exe: String, _ args: String...) -> String? { agentCLI(executable: exe, args: args)?.id }
assert(cli("/Users/x/.local/share/claude/versions/2.1.355", "claude") == "claude")
assert(cli("/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe", "claude") == "claude")
assert(cli("/opt/homebrew/bin/node", "node", "/opt/homebrew/bin/claude") == "claude")
assert(cli("/x/.nvm/versions/node/v22/bin/node", "node", "--no-warnings", "/x/lib/node_modules/@anthropic-ai/claude-code/cli.js") == "claude")
assert(cli("/usr/local/bin/node", "node", "/usr/local/lib/node_modules/@openai/codex/bin/codex.js") == "codex")
assert(cli("/usr/local/bin/node", "node", "/x/node_modules/@google/gemini-cli/dist/index.js") == "gemini")
assert(cli("/usr/local/bin/node", "pi") == "pi" && cli("/x/.opencode/bin/opencode", "opencode") == "opencode")
assert(cli("/p/.claude/worktrees/a/node_modules/esbuild/bin/esbuild", "esbuild") == nil)
assert(cli("/usr/local/bin/node", "node", "server.js", "claude") == nil && cli("/bin/zsh", "-zsh") == nil)
assert(arguments(of: getpid()) == CommandLine.arguments && startTime(of: getpid())!.timeIntervalSinceNow < 0)
print("process ok")

// Where the shell finds the CLIs: noise from a profile is skipped, an alias is looked up in PATH
write("bin/claude", ""); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.path + "/bin/claude")
let tools = ShellTools.parse("hello\nalias claude='claude -c'\n/opt/x/codex\noki-path\n/usr/bin:\(home.path)/bin\n")
assert(tools.path.hasSuffix("/bin") && tools.tools == ["claude": home.path + "/bin/claude", "codex": "/opt/x/codex"], "\(tools)")
assert(ShellTools.parse("nothing") == ShellTools())
assert(runTool("/bin/cat", [], input: "x") == "x" && runTool("/bin/sleep", ["9"], timeout: 0.2) == "")
print("tools ok")

// Plugin install: claude's output can be more than a pipe holds (64 KB)
write("bin/fake-claude", "#!/bin/sh\nyes x | head -c 200000\necho installed\n")
try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.path + "/bin/fake-claude")
var installed: (Bool, String)?
Market.install(MarketPlugin(name: "p", marketplace: "m", description: "", category: ""), project: home,
               claude: home.path + "/bin/fake-claude", path: "/usr/bin:/bin") { installed = ($0, $1) }
let deadline = Date().addingTimeInterval(10)
while installed == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
assert(installed?.0 == true && installed?.1 == "installed", "install \(String(describing: installed))")
print("install ok")

// Sessions of the other CLIs, from files in their own formats
let past = Date.distantPast
let cx = ".codex/sessions/2026/09/17/rollout-b.jsonl"
let cxHead = #"{"type":"session_meta","payload":{"id":"c1","cwd":"/p","source":"cli","timestamp":"2026-09-17T08:00:00.000Z"}}"# + "\n" + #"{"type":"turn_context","payload":{"model":"gpt-x"}}"# + "\n" + #"{"type":"event_msg","payload":{"type":"task_started"}}"# + "\n"
write(cx, cxHead)
assert(CodexCLI().sessions(cwd: "/p", since: past).map(\.state) == [.working] && CodexCLI().sessions(cwd: "/q", since: past).isEmpty)
write(cx, cxHead + #"{"type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"total_tokens":50},"model_context_window":200}}}"# + "\n" + #"{"type":"event_msg","payload":{"type":"task_complete"}}"# + "\n")
let c1 = CodexCLI().sessions(cwd: "/p", since: past)[0]
assert(c1.state == .yourTurn && c1.status.modelID == "gpt-x" && c1.status.contextPercent == 25 && c1.status.projectDir == "/p", "\(c1)")
assert(CodexCLI().sessions(cwd: "/p", since: Date() + 60).isEmpty && c1.file.hasSuffix(cx) && modified(c1.file) > past)

write(".pi/agent/sessions/--a-b--/1_p1.jsonl", #"{"type":"session","id":"p1","cwd":"/a/b","timestamp":"2026-09-17T08:00:00.000Z"}"# + "\n" + #"{"type":"message","message":{"role":"user"}}"# + "\n" + #"{"type":"message","message":{"role":"assistant","provider":"o","model":"m","stopReason":"stop","usage":{"totalTokens":7,"cost":{"total":0.5}}}}"# + "\n")
let p1 = PiCLI().sessions(cwd: "/a/b", since: past)[0]
assert(p1.id == "p1" && p1.state == .yourTurn && p1.status.cost == 0.5 && p1.status.modelID == "o/m" && p1.status.contextTokens == 7)

write(".gemini/projects.json", #"{"projects":{"/g":"g"}}"#)
let gm = ".gemini/tmp/g/chats/session-1.jsonl", gmHead = #"{"sessionId":"g1","startTime":"2026-09-17T08:00:00.000Z","kind":"main"}"# + "\n"
write(gm, gmHead + #"{"id":"1","type":"user"}"# + "\n" + #"{"$set":{"lastUpdated":"x"}}"# + "\n")
assert(GeminiCLI().sessions(cwd: "/g", since: past).map(\.state) == [.working])
write(gm, gmHead + #"{"id":"2","type":"gemini","model":"gemini-x","tokens":{"total":9}}"# + "\n")
assert(GeminiCLI().sessions(cwd: "/g", since: past)[0].status.model == "gemini-x" && GeminiCLI().sessions(cwd: "/g", since: past)[0].state == .yourTurn)

func sqlite(_ sql: String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = [home.path + "/.local/share/opencode/opencode.db", sql]; try! p.run(); p.waitUntilExit(); assert(p.terminationStatus == 0)
}
assert(OpenCodeCLI().sessions(cwd: "/o", since: past).isEmpty)
write(".local/share/opencode/opencode.db", "")
sqlite(#"create table session(id,directory,parent_id,time_created,time_updated,cost); create table message(id,session_id,time_created,data); insert into session values('ses_1','/o',null,1000,2000,0.25),('sub','/o','ses_1',1500,2000,0); insert into message values('a','ses_1',1,'{"role":"user","model":{"providerID":"o","modelID":"m"}}')"#)
assert(OpenCodeCLI().sessions(cwd: "/o", since: past).map(\.id) == ["ses_1"] && OpenCodeCLI().sessions(cwd: "/o", since: past)[0].state == .working)
sqlite(#"insert into message values('b','ses_1',2,'{"role":"assistant","providerID":"o","modelID":"m","finish":"stop","time":{"completed":3},"tokens":{"input":5,"output":1,"cache":{"read":4}}}')"#)
let o1 = OpenCodeCLI().sessions(cwd: "/o", since: past)[0]
assert(o1.state == .yourTurn && o1.status.contextTokens == 10 && o1.status.cost == 0.25 && o1.status.modelID == "o/m")
assert(OpenCodeCLI().sessions(cwd: "/o", since: Date()).isEmpty)
print("sessions ok")

// Which session a tab is in: never another tab's; alone it follows /new, beside another it stays
func ses(_ id: String, _ t: Double) -> AgentSession { AgentSession(id: id, created: Date(timeIntervalSince1970: t), updated: Date(), status: p1.status, state: .working) }
let two = [ses("a", 1), ses("b", 2)]
assert(pickSession(two, bound: nil, taken: ["b"], shared: true)?.id == "a")
assert(pickSession(two, bound: "a", taken: [], shared: true)?.id == "a" && pickSession(two, bound: "a", taken: [], shared: false)?.id == "b")
assert(pickSession([], bound: "a", taken: [], shared: false) == nil)
assert(SavedTab.Resume(transcript: "", model: "o/m", agent: "opencode", session: "ses_1").command == "opencode --session ses_1 --model o/m")
assert(SavedTab.Resume(transcript: "", model: nil, agent: "codex", session: "x; rm -rf ~").command == nil)
print("pick ok")

// File watching: a change is reported; a worktree's git folder is watched too; build output is noise
write("w/.git", "gitdir: ../real/.git/worktrees/w\n")
assert(watchRoots(of: home.appendingPathComponent("w/")).count == 2 && watchRoots(of: sub2) == [repo.path])
assert(isNoise("/p/node_modules/x/a.js") && !isNoise("/p/Sources/a.swift") && !isNoise("/p/.git/HEAD"))
var seen: [String] = []
let watcher = FileWatcher([repo.path], latency: 0.05) { seen += $0 }
let until = Date() + 10
RunLoop.main.run(until: Date() + 0.3)
write("repo/watched.txt", "x")
while !seen.contains(where: { $0.hasSuffix("watched.txt") }), Date() < until { RunLoop.main.run(until: Date() + 0.05) }
assert(seen.contains { $0.hasSuffix("watched.txt") }, "\(seen)")
withExtendedLifetime(watcher) {}
print("watch ok")

// Claude's input box: its upper line, the narrow pet's row, nothing for a dialog or a lone line
func screen(_ lines: [String]) -> [[Character]] { lines.map { Array($0.padding(toLength: 60, withPad: " ", startingAt: 0)) } }
let bar = String(repeating: "─", count: 46), full = String(repeating: "─", count: 60)
assert(inputBoxTop(in: screen(["text", "", bar + "   /\\____/\\", "❯ a", "  b", bar + "   \\  .Y.  /", "  auto"])) == 2)
assert(inputBoxTop(in: screen([full, "text", "      ^✻\\/✻^ Laundry  [-]", "", full, "❯", full, "  auto"])) == 2)
assert(inputBoxTop(in: screen([full, " Do you want to proceed?", full])) == nil && inputBoxTop(in: screen(["a", full])) == nil && inputBoxTop(in: []) == nil)
let typed = screen(["$ old", full, "❯ a", "  b", "  c", full, "  auto"])
assert(inputRows(cursor: 2, in: typed) == 2...4 && inputRows(cursor: 4, in: typed) == 2...4) // every line of the prompt
assert(inputRows(cursor: 6, in: typed) == 6...6 && inputRows(cursor: 0, in: screen(["$ ls"])) == 0...0 && inputRows(cursor: 0, in: []) == 0...0)
print("input box ok")

// Extensions: box headers, output, a hung script killed with its children; theme files; color codes
Extensions.install()
func box(_ name: String, _ text: String, mode: Int = 0o755) {
    write(".okiterm/boxes/" + name, text)
    try! fm.setAttributes([.posixPermissions: mode], ofItemAtPath: home.path + "/.okiterm/boxes/" + name)
}
box("a.sh", "#!/bin/sh\n# title: My box\n# every: 0.1\npwd; echo oops >&2")
box("b", "#!/bin/sh\nyes | cat")
box("notes.txt", "x", mode: 0o644)
let boxes = PanelBox.load(Extensions.boxes)
assert(boxes.map(\.id) == ["a.sh", "b"] && boxes[0].title == "My box" && boxes[0].every == 2 && boxes[1].title == "b" && boxes[1].every == 30)
let boxOut = boxes[0].run(project: proj.path, path: nil)
assert(boxOut.count == 2 && boxOut[0].hasSuffix("/proj") && boxOut[1] == "oops", "\(boxOut)")
assert(boxes[1].run(project: nil, path: nil).count == 40)
_ = runTool("/bin/sh", ["-c", "sleep 4321 | cat"], timeout: 0.3)
usleep(200_000)
assert(runTool("/usr/bin/pgrep", ["-f", "^sleep 4321"]).isEmpty)
let example = Extensions.guide.components(separatedBy: "```json\n")[1].components(separatedBy: "```")[0]
write(".okiterm/themes/mine.json", example)
write(".okiterm/themes/bad.json", example.replacingOccurrences(of: "#101418", with: "#10141"))
let themes = Extensions.loadThemes()
assert(themes.broken == ["bad.json"] && themes.schemes.map(\.name) == ["My Theme"] && themes.schemes[0].bg == 0x101418 && !themes.schemes[0].light)
let runs = colorRuns("a\u{1B}[1;32mb\u{1B}[0mc\u{1B}[2K\u{1B}[91md\u{1B}[38;5;31me")
assert(runs.map(\.text) == ["a", "b", "c", "d", "e"] && runs.map(\.color) == [nil, 2, nil, 9, 9], "\(runs)")
print("extensions ok")
