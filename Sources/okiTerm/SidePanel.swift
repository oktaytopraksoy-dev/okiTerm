import SwiftUI

/// Terminal palette colors for SwiftUI (same values the terminal uses, see Theme.palette).
enum Ansi {
    private static func c(_ i: Int) -> Color { Color(nsColor: NSColor(hex: Theme.palette[i])) }
    // Computed so a theme change shows up on the next redraw.
    static var red: Color { c(9) }
    static var green: Color { c(10) }
    static var yellow: Color { c(11) }
    static var blue: Color { c(12) }
    static var magenta: Color { c(13) }
    static var cyan: Color { c(14) }
    static var dim: Color { c(8) }
    static var text: Color { Theme.current.light ? white.opacity(0.85) : c(7) }
    /// Strongest text. The palettes' "white" is the background's color in a light theme.
    static var white: Color { Theme.current.light ? Color(nsColor: NSColor(hex: Theme.current.fg)) : c(15) }
    /// Text on a filled accent color.
    static var onAccent: Color { Theme.current.light ? .white : .black }
    static var bg: Color { Color(nsColor: Theme.background) }
    static var line: Color { Theme.current.light ? white.opacity(0.2) : Color(nsColor: NSColor(hex: 0x3A3A3A)) }
    static let font = Font(Theme.font)

    /// 16 vivid project colors, far enough apart to tell neighbours apart in the tab bar.
    private static let projectHexes: [UInt32] = [
        0x3DF5F0, 0xFF5EE0, 0xFFE14D, 0x3DF58B, 0x3DA9FF, 0xFF4D5E, 0xFF9F43, 0xA66BFF,
        0xB8F53D, 0xFF8FB1, 0x2EC4B6, 0xFFC94D, 0x7CC4FF, 0xFF7A5C, 0xD08CFF, 0x7CFFC4,
    ]
    private static let vivid = projectHexes.map { Color(nsColor: NSColor(hex: $0)) }
    private static let deep = projectHexes.map { Color(nsColor: NSColor(hex: $0).blended(withFraction: 0.5, of: .black)!) } // readable on white
    static var projectColors: [Color] { Theme.current.light ? deep : vivid }

    /// project path → palette index, for projects seen this run.
    @MainActor private static var assigned: [String: Int] = [:]

    /// Color of a project folder. Starts from a stable hash (same project → same color across
    /// launches); if another open project already has that color, takes the next free one.
    @MainActor static func project(_ url: URL?) -> Color {
        guard let url else { return dim }
        if let i = assigned[url.path] { return projectColors[i] }
        let open = Set(Tabs.shared.sessions.compactMap(\.project?.path))
        let taken = Set(assigned.filter { open.contains($0.key) }.values)
        let hash = url.path.utf8.reduce(5381) { ($0 &* 33) &+ Int($1) } // djb2: stable, unlike hashValue
        let start = abs(hash) % projectColors.count
        let i = (0..<projectColors.count).map { (start + $0) % projectColors.count }
            .first { !taken.contains($0) } ?? start
        assigned[url.path] = i
        return projectColors[i]
    }
}

// MARK: - Model (state + keyboard navigation)

/// Everything the panel shows and does, plus a cursor so it can be driven by keyboard only.
/// ⌘] focuses the panel; while focused, AppDelegate routes key presses to `key(_:)`.
@MainActor
final class PanelModel: ObservableObject {
    static let shared = PanelModel()

    @Published var focused = false
    /// Which keyboard-driven column has focus: the right panel or the left todo drawer.
    enum Area { case panel, todo }
    @Published private(set) var area = Area.panel
    @Published var showTodo = UserDefaults.standard.bool(forKey: "showTodo") {
        didSet { UserDefaults.standard.set(showTodo, forKey: "showTodo") }
    }
    @Published var cursor: String?
    @Published private(set) var project: URL?
    @Published private(set) var skills: [Skill] = []
    @Published private(set) var library: [Skill] = []
    @Published private(set) var plugins: [Skills.Plugin] = []
    @Published private(set) var user: [Skill] = []
    @Published var showLibrary = false
    @Published var showUser = false
    @Published private(set) var todos: [Todo] = []
    @Published var showDone = false
    @Published var adding = false { didSet { if !adding { allSelected = false } } } // typing a new TODO item
    @Published var draft = ""
    @Published var allSelected = false // ⌘A in the new item or the search: the next key replaces the text
    @Published var query = ""
    @Published var searching = false
    @Published private(set) var note: (text: String, ok: Bool)?
    @Published private(set) var installing: String?
    @Published private(set) var git: GitStatus?
    @Published private(set) var codex: CodexLimits?
    @Published var diff: Diff?
    private var gitBusy = false
    weak var session: Session?
    private var market = Market.all()

    // Empty query lists the whole marketplace: show a taste. A search shows every hit (panel scrolls).
    var results: [MarketPlugin] {
        let hits = Market.search(market, query)
        return query.trimmingCharacters(in: .whitespaces).isEmpty ? Array(hits.prefix(8)) : hits
    }
    var resultCount: Int { Market.search(market, query).count }
    var installed: Set<String> { Set(plugins.map(\.id)) }

    // MARK: Data

    func show(project: URL?, session: Session) {
        self.session = session
        if project != self.project { self.project = project; git = nil; watch(); reload() }
    }

    private var watcher: FileWatcher?
    private var lastReload = Date.distantPast, reloadQueued = false

    /// Picks up changes made outside okiTerm (by the CLIs, an editor, git).
    private func watch() {
        guard let project else { watcher = nil; return }
        let shared = [".claude/settings.json", ".claude/plugins", ".claude/skills", ".okiterm/skills", ".okiterm/libraries.txt", ".codex/sessions"]
        watcher = FileWatcher(watchRoots(of: project) + shared.map { home.appendingPathComponent($0).path }, latency: 0.5) { paths in
            guard paths.contains(where: { !isNoise($0) }) else { return }
            MainActor.assumeIsolated { PanelModel.shared.changed() }
        }
    }

    /// At most one reload every 2 seconds: a build or an install touches thousands of files.
    private func changed() {
        guard !reloadQueued else { return }
        reloadQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 2 - Date().timeIntervalSince(lastReload))) { [self] in
            reloadQueued = false
            reload()
        }
    }

    func reload() {
        guard let project else { return }
        lastReload = Date()
        let s = Skills.project(project)
        if s != skills { withAnimation(.snappy(duration: 0.2)) { skills = s } }
        library = Skills.available(for: project)
        let p = Skills.plugins(for: project)
        if p != plugins { plugins = p }
        if user.isEmpty { user = Skills.user() }
        let t = TodoFile.load(project)
        if t != todos { todos = t }
        loadGit(project)
    }

    /// git (slow in a large repository) and the Codex logs are read off the main thread, one run at a time.
    private func loadGit(_ project: URL) {
        guard !gitBusy else { return }
        gitBusy = true
        Task {
            let (g, c) = await Task.detached { (GitStatus.load(project), CodexLimits.load()) }.value
            gitBusy = false
            if c != codex { codex = c }
            if self.project != project { return self.project.map(loadGit) ?? () } // switched meanwhile
            if g != git { git = g }
        }
    }

    private func showDiff(_ file: GitStatus.File) {
        guard let project else { return }
        Task {
            let text = await Task.detached { GitStatus.diff(file, in: project) }.value
            diff = Diff(title: file.path, text: text)
        }
    }

    // MARK: Items, in on-screen order

    struct Item {
        let id: String
        let action: () -> Void
        var delete: (() -> Void)? = nil
    }

    var items: [Item] {
        var out = Tabs.shared.sessions.filter(\.agentActive).map { s in
            Item(id: "tab:\(s.id)") { [unowned self] in
                Tabs.shared.select(s.id)
                focused = false
            }
        }
        if let session, session.status != nil {
            out.append(Item(id: "compact") { session.runSlash(session.agent.compact) })
        }
        let extensions = ExtensionModel.shared
        let extensionItems = extensions.boxes.map { box in Item(id: "box:\(box.id)") { extensions.toggle(box) } }
            + [Item(id: "box+") { [unowned self] in createBox() }]
        guard let project else { return out + extensionItems }
        out.append(Item(id: "todo:add") { [unowned self] in
            if !focused || area != .todo { focus(.todo) }
            cursor = "todo:add"
            adding = true
        })
        let todoItem = { [unowned self] (todo: Todo) in
            Item(id: "todo:\(todo.line)",
                 action: { [unowned self] in run { try TodoFile.toggle(todo, in: project) } },
                 delete: { [unowned self] in run { try TodoFile.remove(todo, in: project) } })
        }
        out += todos.filter { !$0.done }.map(todoItem)
        if todos.contains(where: \.done) {
            out.append(Item(id: "todo:done") { [unowned self] in showDone.toggle() })
            if showDone { out += todos.filter(\.done).map(todoItem) }
        }
        for file in git?.files.prefix(GitBox.limit) ?? [] {
            out.append(Item(id: "git:\(file.path)") { [unowned self] in showDiff(file) })
        }
        guard AgentCatalog.shared.has("claude") else { return out + extensionItems }
        out.append(Item(id: "create") { [unowned self] in createSkill() })
        for skill in skills {
            out.append(Item(id: "skill:\(skill.id)",
                            action: { [unowned self] in run { try Skills.setEnabled(skill, !skill.enabled, project: project) } },
                            delete: { [unowned self] in afterUIEvent { self.trash(skill) } }))
        }
        out.append(Item(id: "library") { [unowned self] in showLibrary.toggle() })
        if showLibrary {
            for skill in library {
                out.append(Item(id: "lib:\(skill.id)") { [unowned self] in run { try Skills.add(skill, to: project) } })
            }
        }
        for plugin in plugins {
            out.append(Item(id: "plugin:\(plugin.id)") { [unowned self] in
                run { try Skills.setPlugin(plugin, enabled: !plugin.enabled, project: project) }
            })
        }
        out.append(Item(id: "user") { [unowned self] in showUser.toggle() })
        out.append(Item(id: "search") { [unowned self] in searching = true })
        for plugin in results {
            out.append(Item(id: "market:\(plugin.id)") { [unowned self] in afterUIEvent { self.install(plugin) } })
        }
        return out + extensionItems
    }

    private func addTodo() {
        guard let project, !draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        run { try TodoFile.add(draft, to: project) }
        draft = ""
    }

    // MARK: Actions

    private func run(_ action: () throws -> Void) {
        do { try action(); note = nil } catch { note = (error.localizedDescription, false) }
        reload()
    }

    private func trash(_ skill: Skill) {
        if termConfirm(L("\(skill.name) çöp kutusuna taşınsın mı?", "Move \(skill.name) to the Trash?"), detail: StreamMode.hide(skill.url.path), ok: L("Çöpe taşı", "Move to Trash")) {
            run { try Skills.trash(skill) }
        }
    }

    /// Hands off to Claude: types a skill-creator request into claude's input, without sending it.
    private func createSkill() {
        guard let session, session.claudeRunning else {
            note = (L("önce bu sekmede claude'u başlat", "start claude in this tab first"), false)
            return
        }
        unfocus()
        session.send("\u{15}" + L("skill-creator skill'ini kullanarak bu projeye yeni bir skill oluştur: ", "Use the skill-creator skill to create a new skill for this project: "))
    }

    /// Types a request for a new panel box into the CLI running in this tab, without sending it.
    private func createBox() {
        guard let session, session.runningAgent != nil else {
            note = (L("önce bu sekmede bir CLI başlat", "start a CLI in this tab first"), false)
            return
        }
        unfocus()
        session.send("\u{15}" + L("~/.okiterm/EXTENDING.md dosyasını oku ve okiTerm paneline şunu gösteren bir kutu ekle: ", "Read ~/.okiterm/EXTENDING.md and add a box to the okiTerm panel that shows: "))
    }

    private func install(_ plugin: MarketPlugin) {
        guard let project, installing == nil else { return }
        if installed.contains(plugin.id) { note = (L("\(plugin.name) zaten kurulu", "\(plugin.name) is already installed"), true); return }
        guard termConfirm(L("\(plugin.name) bu projeye kurulsun mu?", "Install \(plugin.name) in this project?"),
                          detail: "\(plugin.id)\n\(StreamMode.hide(project.path))\n\n" + L("Plugin'ler bilgisayarında kod çalıştırabilir; güvendiğin kaynaklardan kur.", "Plugins can run code on your computer; install only from sources you trust."),
                          ok: L("Kur", "Install")) else { return }
        installing = plugin.id
        note = nil
        let shell = AgentCatalog.shared.shell
        Market.install(plugin, project: project, claude: shell.tools["claude"], path: shell.path) { ok, output in
            MainActor.assumeIsolated {
                let model = PanelModel.shared
                model.installing = nil
                model.note = ok ? (L("✓ \(plugin.name) kuruldu · yeni oturumda aktif", "✓ \(plugin.name) installed · active in a new session"), true) : (output, false)
                model.reload()
            }
        }
    }

    // MARK: Focus + keys

    func focus(_ area: Area) {
        guard project != nil else { return NSSound.beep() }
        market = Market.all() // pick up marketplaces added since launch; search only runs while focused
        if area == .todo { showTodo = true }
        if area != self.area { searching = false; adding = false }
        self.area = area
        focused = true
        if cursor == nil || !areaItems.contains(where: { $0.id == cursor }) { cursor = areaItems.first?.id }
        NSApp.keyWindow?.makeFirstResponder(nil) // terminal stops receiving keys
    }

    /// Todo shortcut: closed → open and focus it; open but elsewhere → focus it; focused → close.
    func toggleTodo() {
        if showTodo && focused && area == .todo {
            showTodo = false
            unfocus()
        } else {
            focus(.todo)
            if project == nil { showTodo.toggle() } // no project: still lets the drawer open/close
        }
    }

    func unfocus() {
        focused = false
        searching = false
        adding = false
        draft = ""
        if let id = Tabs.shared.selected { Tabs.shared.select(id) } // gives focus back to the terminal
    }

    /// Returns true when the panel used the key.
    func key(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if adding || searching {
            let text = adding ? draft : query
            if mods == .command, event.keyCode == 0 { allSelected = !text.isEmpty; return true } // ⌘A
            let all = allSelected && !text.isEmpty
            allSelected = false
            let delete = event.keyCode == 51 || event.keyCode == 117
            if delete, all || mods == .command { // ⌘⌫ empties it too, like in the terminal
                if adding { draft = "" } else { query = "" }
                return true
            }
            if all, mods.subtracting(.option).isEmpty, isText(event.characters ?? "") {
                if adding { draft = "" } else { query = "" }
            }
        }
        if !mods.isEmpty { return false } // ⌘ shortcuts keep working
        let chars = event.characters ?? ""

        if adding {
            switch event.keyCode {
            case 53: draft = ""; adding = false                 // esc: cancel
            case 36: addTodo()                                  // enter: add, keep typing the next one
            case 51: if !draft.isEmpty { draft.removeLast() }   // ⌫
            default: if isText(chars) {
                draft += chars
            }
            }
            return true
        }

        if searching {
            switch event.keyCode {
            case 53: query = ""; searching = false              // esc: clear
            case 36, 125: searching = false; move(1)            // enter / ↓: into the results
            case 51: if !query.isEmpty { query.removeLast() }   // ⌫
            default: if let c = chars.first, c.isLetter || c.isNumber || c == " " || c == "-" {
                query.append(c)
            }
            }
            return true
        }

        switch event.keyCode {
        case 126: move(-1)                                      // ↑
        case 125: move(1)                                       // ↓
        case 36, 49: current?.action()                          // enter, space
        case 51, 117: current?.delete?()                        // ⌫, fn⌫
        case 53: unfocus()                                      // esc
        default:
            // In the todo drawer typing starts a new item; in the panel, a marketplace search.
            if area == .todo, let c = chars.first, c.isLetter || c.isNumber {
                cursor = "todo:add"
                adding = true
                draft = String(c)
            } else if area == .panel, let c = chars.first, c == "/" || c.isLetter {
                cursor = "search"
                searching = true
                query = c == "/" ? query : String(c)
            }
        }
        return true
    }

    private var current: Item? { items.first { $0.id == cursor } }

    /// Items of the focused column only: arrows never jump between the two.
    private var areaItems: [Item] { items.filter { $0.id.hasPrefix("todo:") == (area == .todo) } }

    private func move(_ delta: Int) {
        let list = areaItems
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == cursor } ?? -delta
        cursor = list[min(max(i + delta, 0), list.count - 1)].id
    }
}

/// Characters a key types; arrows and function keys come as private-use ones.
func isText(_ chars: String) -> Bool {
    !chars.isEmpty && chars.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }
}

// MARK: - View

/// Right-hand summary drawn like a TUI: titled boxes, block-character bars, [✓] checkboxes.
struct SidePanel: View {
    @ObservedObject var tabs: Tabs
    @ObservedObject var session: Session
    @ObservedObject private var model = PanelModel.shared
    @ObservedObject private var catalog = AgentCatalog.shared
    @AppStorage(Lang.key) private var language = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.focused && model.area == .panel {
                        Text(L("↑↓ gez · ⏎ seç · ⌫ sil · / ara · esc çık", "↑↓ move · ⏎ select · ⌫ delete · / find · esc exit"))
                            .foregroundStyle(Ansi.onAccent).padding(.horizontal, 4).background(Ansi.cyan)
                    }
                    if catalog.has("claude") || model.codex != nil { usage }
                    SessionsBox(tabs: tabs)
                    sessionSummary
                    AgentsBox(session: session)
                    if model.project != nil {
                        GitBox()
                        if catalog.has("claude") { // both manage Claude Code's own folders
                            skillsBox
                            marketBox
                        }
                    }
                    ExtensionBoxes(session: session)
                    if let note = model.note {
                        Text(note.text).foregroundStyle(note.ok ? Ansi.green : Ansi.red)
                    }
                }
                .padding(10)
            }
            .onChange(of: model.cursor) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
            }
        }
        .frame(width: 340)
        .background(Ansi.bg)
        .overlay(alignment: .leading) {
            Rectangle().fill(model.focused && model.area == .panel ? Ansi.cyan : .clear).frame(width: 2) // focus indicator
        }
        .font(Ansi.font)
        .foregroundStyle(Ansi.text)
        .onAppear { model.show(project: session.project, session: session) }
        .onChange(of: session.project) { _, p in model.show(project: p, session: session) }
    }

    // MARK: Usage (account-wide)

    private var usage: some View {
        Box(L("kullanım", "usage"), color: Ansi.cyan) {
            if catalog.has("claude") { claudeUsage }
            if let codex = model.codex {
                Text("codex").foregroundStyle(Ansi.yellow).padding(.top, catalog.has("claude") ? 6 : 0)
                if codex.windows.isEmpty { Comment(L("güncel veri yok · codex çalışınca gelir", "no current data · shows once codex runs")) }
                ForEach(codex.windows, id: \.minutes) { w in
                    Gauge(label: w.minutes < 1440 ? "\(w.minutes / 60)" + L("s", "h") : "\(w.minutes / 1440)" + L("g", "d"),
                          percent: w.percent, resetsAt: w.resetsAt)
                }
            }
        }
    }

    @ViewBuilder private var claudeUsage: some View {
        let s = tabs.account
        let active = ClaudeBridge.configDir(of: s?.transcriptPath)
        KeyValue(L("hesap", "account"), ClaudeBridge.email(configDir: active).map { StreamMode.hide($0) } ?? L("giriş yok", "not logged in"), Ansi.green)
        if s?.fiveHour == nil && s?.week == nil { Comment(L("ilk yanıttan sonra görünür", "shows after the first reply")) }
        if let five = s?.fiveHour { Gauge(label: L("5s", "5h"), percent: five, resetsAt: s?.fiveHourReset) }
        if let week = s?.week { Gauge(label: L("7g", "7d"), percent: week, resetsAt: s?.weekReset) }
        let other = tabs.otherAccount
        if s?.nearLimit != nil { // the alert asks once; these stay for "Sonra"
            if let other {
                Text(L("limit yakın → \(StreamMode.hide(other.email)) ile devam ↗", "near limit → continue on \(StreamMode.hide(other.email)) ↗")).foregroundStyle(Ansi.yellow).lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture { tabs.continueOnOtherAccount() }
            }
            Text(L("limit yakın → Codex'e aktar ↗", "near limit → hand off to Codex ↗")).foregroundStyle(Ansi.yellow)
                .contentShape(Rectangle())
                .onTapGesture { tabs.startCodex() }
        }
        let otherDir = active == ClaudeBridge.mainConfigDir ? ClaudeBridge.secondConfigDir : ClaudeBridge.mainConfigDir
        if let email = ClaudeBridge.email(configDir: otherDir) {
            Comment(L("diğer: \(StreamMode.hide(email))", "other: \(StreamMode.hide(email))"))
        } else if otherDir == ClaudeBridge.secondConfigDir {
            Text(L("diğer hesap: giriş yap ↗", "other account: log in ↗")).foregroundStyle(Ansi.dim)
                .contentShape(Rectangle())
                .onTapGesture { tabs.loginSecondAccount() }
        }
    }

    // MARK: This tab's session

    private var sessionSummary: some View {
        Box(L("oturum", "session"), color: Ansi.magenta) {
            if let s = session.status {
                if session.claudeStatus == nil { KeyValue("cli", session.agent.name, Ansi.magenta) }
                KeyValue("model", s.model ?? "—", Ansi.blue)
                Gauge(label: "ctx", percent: s.contextPercent)
                if let used = s.contextTokens {
                    Comment("\(tokens(used)) / \(s.contextSize.map(tokens) ?? "?") token")
                }
                KeyValue("cost", s.cost.map { String(format: "$%.2f", $0) } ?? "—", Ansi.yellow)
                KeyValue("time", s.durationMs.map(duration) ?? "—", Ansi.white)
                HStack(spacing: 0) {
                    Text("diff ").foregroundStyle(Ansi.dim)
                    Spacer()
                    Text("+\(Int(s.linesAdded ?? 0)) ").foregroundStyle(Ansi.green)
                    Text("-\(Int(s.linesRemoved ?? 0))").foregroundStyle(Ansi.red)
                }
                NavRow(id: "compact") {
                    Text("[ compact ]").foregroundStyle(session.agentActive ? Ansi.cyan : Ansi.dim)
                }
                if !session.agentActive { Comment(L("son oturum · kapalı", "last session · closed")) }
            } else {
                Comment(session.agentActive ? L("veri bekleniyor…", "waiting for data…") : L("bu sekmede oturum yok", "no session in this tab"))
            }
        }
    }

    // MARK: Skills

    private var skillsBox: some View {
        Box("skills", color: Ansi.green) {
            HStack(spacing: 0) {
                Text("~/").foregroundStyle(Ansi.dim)
                Text(StreamMode.hide(model.project?.lastPathComponent ?? "")).foregroundStyle(Ansi.project(model.project))
                    .lineLimit(1).truncationMode(.middle)
            }
            NavRow(id: "create") { Text(L("[ + yeni skill oluştur ]", "[ + create a new skill ]")).foregroundStyle(Ansi.cyan) }
                .help(L("Claude'a skill-creator ile yeni skill yazdırır", "Has Claude write a new skill with skill-creator"))

            GroupHeader(L("proje", "project"), count: model.skills.count)
            if model.skills.isEmpty { Comment(L(".claude/skills yok", "no .claude/skills")) }
            ForEach(model.skills) { skill in
                NavRow(id: "skill:\(skill.id)") { Check(on: skill.enabled, label: skill.name) }
                    .help(skill.description)
            }

            NavRow(id: "library") {
                GroupHeader(L("kütüphaneden ekle", "add from library"), count: model.library.count, open: model.showLibrary)
            }
            if model.showLibrary {
                ForEach(model.library) { skill in
                    NavRow(id: "lib:\(skill.id)") {
                        HStack(spacing: 0) { Text("  + ").foregroundStyle(Ansi.green); Text(skill.name) }
                    }
                    .help(skill.description)
                }
            }

            GroupHeader("plugin", count: model.plugins.count)
            ForEach(model.plugins) { plugin in
                NavRow(id: "plugin:\(plugin.id)") {
                    HStack(spacing: 0) {
                        Check(on: plugin.enabled, label: plugin.name)
                        Text("\(plugin.skills.count)").foregroundStyle(Ansi.dim)
                    }
                }
                .help(plugin.skills.isEmpty ? L("skill yok (MCP/LSP/hook plugin'i)", "no skills (MCP/LSP/hook plugin)") : plugin.skills.joined(separator: ", "))
            }

            NavRow(id: "user") { GroupHeader(L("kullanıcı", "user"), count: model.user.count, open: model.showUser) }
            if model.showUser {
                ForEach(model.user) { skill in
                    Text("  · \(skill.name)").lineLimit(1).help(skill.description)
                }
            }
            Comment(L("değişiklik yeni oturumda geçerli", "changes apply in a new session"))
        }
    }

    // MARK: Marketplace (skill finder)

    private var marketBox: some View {
        Box("marketplace", color: Ansi.yellow) {
            NavRow(id: "search") {
                HStack(spacing: 0) {
                    Text("/ ").foregroundStyle(Ansi.yellow)
                    Text(model.query.isEmpty && !model.searching ? L("ara…", "search…") : model.query)
                        .foregroundStyle(model.query.isEmpty ? Ansi.dim : Ansi.white)
                        .background(model.searching && model.allSelected ? Ansi.blue.opacity(0.5) : .clear)
                    if model.searching { Text("█").foregroundStyle(Ansi.cyan) } // text cursor
                    Spacer()
                    Text("\(model.resultCount)").foregroundStyle(Ansi.dim)
                }
            }
            ForEach(model.results) { plugin in
                NavRow(id: "market:\(plugin.id)") {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            if model.installing == plugin.id {
                                Text("[…] ").foregroundStyle(Ansi.yellow)
                            } else if model.installed.contains(plugin.id) {
                                Text("[✓] ").foregroundStyle(Ansi.green)
                            } else {
                                Text("[↓] ").foregroundStyle(Ansi.cyan)
                            }
                            Text(plugin.name).foregroundStyle(Ansi.white).lineLimit(1)
                        }
                        Text("    " + plugin.description).foregroundStyle(Ansi.dim).lineLimit(1)
                    }
                }
                .help(plugin.description)
            }
            if model.resultCount > model.results.count {
                Comment(L("+\(model.resultCount - model.results.count) plugin · görmek için ara", "+\(model.resultCount - model.results.count) plugins · search to see them"))
            }
        }
    }

    private func tokens(_ n: Double) -> String { n >= 1000 ? String(format: "%.1fk", n / 1000) : "\(Int(n))" }

    private func duration(_ ms: Double) -> String {
        let m = Int(ms / 60000)
        return m >= 60 ? L("\(m / 60)sa \(m % 60)dk", "\(m / 60)h \(m % 60)m") : L("\(m)dk", "\(m)m")
    }
}

// MARK: - Todo drawer (left)

/// The project's TODO.md, in a drawer that slides in from the left.
struct TodoPanel: View {
    @ObservedObject var session: Session
    @ObservedObject private var model = PanelModel.shared
    @AppStorage(Lang.key) private var language = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.focused && model.area == .todo {
                        Text(L("↑↓ gez · ⏎ işaretle · ⌫ sil · yaz: ekle · esc çık", "↑↓ move · ⏎ check · ⌫ delete · type: add · esc exit"))
                            .foregroundStyle(Ansi.onAccent).padding(.horizontal, 4).background(Ansi.cyan)
                    }
                    Box("todo", color: Ansi.red) {
                        if model.project == nil { Comment(L("proje klasörü yok", "no project folder")) }
                        NavRow(id: "todo:add") {
                            HStack(spacing: 0) {
                                Text("+ ").foregroundStyle(Ansi.cyan)
                                if model.adding {
                                    Text(model.draft).foregroundStyle(Ansi.white).background(model.allSelected ? Ansi.blue.opacity(0.5) : .clear)
                                    Text("█").foregroundStyle(Ansi.cyan)
                                } else {
                                    Text(L("ekle…", "add…")).foregroundStyle(Ansi.dim)
                                }
                            }
                        }
                        .help(L("Yeni madde · ⏎ ekle · esc vazgeç", "New item · ⏎ add · esc cancel"))
                        let open = model.todos.filter { !$0.done }, done = model.todos.filter(\.done)
                        if model.todos.isEmpty { Comment(L("TODO.md boş · ilk madde dosyayı oluşturur", "TODO.md is empty · the first item creates it")) }
                        ForEach(open) { TodoRow(todo: $0) }
                        if !done.isEmpty {
                            NavRow(id: "todo:done") { GroupHeader(L("bitti", "done"), count: done.count, open: model.showDone) }
                            if model.showDone { ForEach(done) { TodoRow(todo: $0) } }
                        }
                    }
                }
                .padding(10)
            }
            .onChange(of: model.cursor) { _, id in
                if let id, id.hasPrefix("todo:") { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
            }
        }
        .frame(width: 300)
        .background(Ansi.bg)
        .overlay(alignment: .trailing) {
            Rectangle().fill(model.focused && model.area == .todo ? Ansi.cyan : .clear).frame(width: 2)
        }
        .font(Ansi.font)
        .foregroundStyle(Ansi.text)
        // Same data source as the right panel; either one keeps the model on this tab's project.
        .onAppear { model.show(project: session.project, session: session) }
        .onChange(of: session.project) { _, p in model.show(project: p, session: session) }
    }
}

// MARK: - TUI building blocks

/// A selectable line: highlighted under the keyboard cursor, clickable with the mouse.
struct NavRow<Content: View>: View {
    let id: String
    @ViewBuilder let content: Content
    @ObservedObject private var model = PanelModel.shared
    @State private var hover = false

    var body: some View {
        let selected = model.focused && model.cursor == id
        HStack(spacing: 0) {
            Text(selected ? "›" : " ").foregroundStyle(Ansi.cyan).frame(width: 12, alignment: .leading)
            content
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
        .background(selected ? Ansi.cyan.opacity(0.22) : hover ? Ansi.line.opacity(0.5) : .clear)
        .contentShape(Rectangle())
        .id(id)
        .onHover { hover = $0 }
        .onTapGesture {
            // Typing rows need the panel focused, or keys keep going to the terminal.
            if id == "search" || id == "todo:add" { model.focus(id == "search" ? .panel : .todo) }
            model.cursor = id
            model.items.first { $0.id == id }?.action()
        }
    }
}

/// `[ ] item` / `[x] item` (done ones dimmed and struck through); click toggles, ✕ deletes.
private struct TodoRow: View {
    let todo: Todo
    @ObservedObject private var model = PanelModel.shared
    @State private var hover = false

    var body: some View {
        NavRow(id: "todo:\(todo.line)") {
            HStack(alignment: .top, spacing: 0) {
                Text(todo.done ? "[x] " : "[ ] ").foregroundStyle(todo.done ? Ansi.green : Ansi.white)
                Text(todo.text).foregroundStyle(todo.done ? Ansi.dim : Ansi.white)
                    .strikethrough(todo.done, color: Ansi.dim)
                    .fixedSize(horizontal: false, vertical: true) // wrap, never cut: this is the only place to read it
                Spacer(minLength: 4)
                Text("✕").foregroundStyle(hover ? Ansi.red : .clear)
                    .onTapGesture { model.items.first { $0.id == "todo:\(todo.line)" }?.delete?() }
            }
        }
        .onHover { hover = $0 }
        .help(todo.text)
    }
}

/// `[✓] name` / `[ ] name` (struck through when off).
struct Check: View {
    let on: Bool
    let label: String
    var body: some View {
        HStack(spacing: 0) {
            Text(on ? "[✓] " : "[ ] ").foregroundStyle(on ? Ansi.green : Ansi.dim)
            Text(label).foregroundStyle(on ? Ansi.white : Ansi.dim)
                .strikethrough(!on, color: Ansi.dim)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
        }
    }
}

/// `▸ title (n)` group header.
struct GroupHeader: View {
    let title: String
    let count: Int
    var open: Bool? = nil
    init(_ title: String, count: Int, open: Bool? = nil) { self.title = title; self.count = count; self.open = open }
    var body: some View {
        HStack(spacing: 0) {
            if let open { Text(open ? "▾ " : "▸ ").foregroundStyle(Ansi.dim) }
            Text(title).foregroundStyle(Ansi.yellow)
            Text(" (\(count))").foregroundStyle(Ansi.dim)
            Spacer()
        }
        .padding(.top, 6)
    }
}

/// A box with its title cut into the top border: ┌─ title ──────┐
struct Box<Content: View>: View {
    let title: String
    let color: Color
    @ViewBuilder let content: Content
    private let scheme = Theme.current // a new background alone must redraw the box too

    init(_ title: String, color: Color, @ViewBuilder content: () -> Content) {
        self.title = title
        self.color = color
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(Rectangle().stroke(Ansi.line, lineWidth: 1))
            .overlay(alignment: .topLeading) {
                Text(" \(title) ")
                    .foregroundStyle(color)
                    .bold()
                    .background(Ansi.bg)
                    .offset(x: 8, y: -9)
            }
            .padding(.top, 8)
    }
}

/// `5s  ██████░░░░░░░░  85%` with the bar colored by level.
struct Gauge: View {
    let label: String
    let percent: Double?
    var resetsAt: Double? = nil
    private let cells = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(label.padding(toLength: 4, withPad: " ", startingAt: 0)).foregroundStyle(Ansi.dim)
                Text(String(repeating: "█", count: filled)).foregroundStyle(color)
                Text(String(repeating: "░", count: cells - filled)).foregroundStyle(Ansi.line)
                Spacer(minLength: 6)
                Text(percent.map { "\(Int($0.rounded()))%" } ?? "—").foregroundStyle(color)
            }
            .animation(.easeOut(duration: 0.3), value: filled)
            if let resetsAt {
                (Text("    ↻ ") + Text(Date(timeIntervalSince1970: resetsAt), style: .relative))
                    .foregroundStyle(Ansi.dim)
            }
        }
    }

    private var filled: Int { Int(((percent ?? 0) / 100 * Double(cells)).rounded()).clamped(0, cells) }

    private var color: Color {
        switch percent ?? 0 {
        case 80...: Ansi.red
        case 60...: Ansi.yellow
        default: Ansi.green
        }
    }
}

struct KeyValue: View {
    let key: String
    let value: String
    let color: Color
    init(_ key: String, _ value: String, _ color: Color) { self.key = key; self.value = value; self.color = color }
    var body: some View {
        HStack(spacing: 0) {
            Text(key).foregroundStyle(Ansi.dim)
            Spacer()
            Text(value).foregroundStyle(color)
        }
    }
}

/// `# hint` in comment gray.
struct Comment: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text("# \(text)").foregroundStyle(Ansi.dim) }
}

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}
