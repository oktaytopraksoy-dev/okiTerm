// Self-check for ClaudeBridge + Skills. Run from an empty temp dir:
//   mkdir -p proj/.git proj/sub && swiftc -o t <repo>/Sources/okiTerm/{ClaudeBridge,Skills}.swift <repo>/Checks/main.swift && ./t
import Foundation
let proj = URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/proj")
// root detection
assert(projectRoot(proj.path + "/sub").path == proj.path)
// cwd of self
assert(cwd(of: getpid()) == FileManager.default.currentDirectoryPath)
// frontmatter
let fm = Skills.frontmatter("---\nname: zod-reference\ndescription: \"Zod: schemas\"\n---\nbody")
assert(fm["name"] == "zod-reference" && fm["description"] == "Zod: schemas")
// add / disable / enable
let lib = Skills.available(for: proj)
assert(!lib.isEmpty, "boilerplate library empty")
try! Skills.add(lib[0], to: proj)
var p = Skills.project(proj); assert(p.count == 1 && p[0].enabled)
try! Skills.setEnabled(p[0], false, project: proj)
p = Skills.project(proj); assert(p.count == 1 && !p[0].enabled && p[0].url.path.contains("skills-disabled"))
assert(!Skills.available(for: proj).contains { $0.url.lastPathComponent == p[0].url.lastPathComponent })
try! Skills.setEnabled(p[0], true, project: proj)
assert(Skills.project(proj)[0].enabled)
// lenient status
try! #"{"context_window":{"used_percentage":null,"total_input_tokens":"weird"},"rate_limits":{"seven_day":{"used_percentage":85}}}"#.write(toFile: "s.json", atomically: true, encoding: .utf8)
let s = ClaudeStatus.load(URL(fileURLWithPath: "s.json"))!
assert(s.contextPercent == nil && s.contextTokens == nil && s.week == 85)
let all = Market.all()
let r = Market.search(all, "skill")
assert(all.count > 300, "market \(all.count)")
assert(Market.search(all, "skill-creator").first?.id == "skill-creator@claude-plugins-official")
assert(r.first.map { $0.name.contains("skill") } == true) // name matches come first
assert(Skills.plugins(for: proj).contains { $0.name == "caveman" && $0.enabled })
print("all ok")
