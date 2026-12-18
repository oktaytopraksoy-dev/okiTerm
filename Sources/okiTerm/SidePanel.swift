import SwiftUI

/// Terminal palette colors for SwiftUI (same values the terminal uses, see Theme.palette).
enum Ansi {
    private static func c(_ i: Int) -> Color { Color(nsColor: NSColor(hex: Theme.palette[i])) }
    static let red = c(9), green = c(10), yellow = c(11), blue = c(12), magenta = c(13), cyan = c(14)
    static let dim = c(8), text = c(7), white = c(15), line = Color(nsColor: NSColor(hex: 0x3A3A3A))
    static let font = Font(Theme.font)

    /// 16 vivid project colors, far enough apart to tell neighbours apart in the tab bar.
    static let projectColors: [Color] = [
        0x3DF5F0, 0xFF5EE0, 0xFFE14D, 0x3DF58B, 0x3DA9FF, 0xFF4D5E, 0xFF9F43, 0xA66BFF,
        0xB8F53D, 0xFF8FB1, 0x2EC4B6, 0xFFC94D, 0x7CC4FF, 0xFF7A5C, 0xD08CFF, 0x7CFFC4,
    ].map { Color(nsColor: NSColor(hex: $0)) }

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
    @Published var cursor: String?
    @Published private(set) var project: URL?
    @Published private(set) var skills: [Skill] = []
    @Published private(set) var library: [Skill] = []
    @Published private(set) var plugins: [Skills.Plugin] = []
    @Published private(set) var user: [Skill] = []
    @Published var showLibrary = false
    @Published var showUser = false
    @Published var query = ""
    @Published var searching = false
    @Published private(set) var note: (text: String, ok: Bool)?
    @Published private(set) var installing: String?
    weak var session: Session?
    private var market = Market.all()

    var results: [MarketPlugin] { Array(Market.search(market, query).prefix(8)) }
    var resultCount: Int { Market.search(market, query).count }
    var installed: Set<String> { Set(plugins.map(\.id)) }

    // MARK: Data

    func show(project: URL?, session: Session) {
        self.session = session
        if project != self.project { self.project = project; reload() }
    }

    func reload() {
        guard let project else { return }
        let s = Skills.project(project)
        if s != skills { withAnimation(.snappy(duration: 0.2)) { skills = s } }
        library = Skills.available(for: project)
        let p = Skills.plugins(for: project)
        if p != plugins { plugins = p }
        if user.isEmpty { user = Skills.user() }
    }

    // MARK: Items, in on-screen order

    struct Item {
        let id: String
        let action: () -> Void
        var delete: (() -> Void)? = nil
    }

    var items: [Item] {
        var out: [Item] = []
        if let session, session.status != nil {
            out.append(Item(id: "compact") { session.runSlash("/compact") })
        }
        guard let project else { return out }
        out.append(Item(id: "create") { [unowned self] in createSkill() })
        for skill in skills {
            out.append(Item(id: "skill:\(skill.id)",
                            action: { [unowned self] in run { try Skills.setEnabled(skill, !skill.enabled, project: project) } },
                            delete: { [unowned self] in trash(skill) }))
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
            out.append(Item(id: "market:\(plugin.id)") { [unowned self] in install(plugin) })
        }
        return out
    }

    // MARK: Actions

    private func run(_ action: () throws -> Void) {
        do { try action(); note = nil } catch { note = (error.localizedDescription, false) }
        reload()
    }

    private func trash(_ skill: Skill) {
        let alert = NSAlert()
        alert.messageText = "\(skill.name) çöp kutusuna taşınsın mı?"
        alert.informativeText = skill.url.path
        alert.addButton(withTitle: "Çöpe taşı")
        alert.addButton(withTitle: "Vazgeç")
        if alert.runModal() == .alertFirstButtonReturn { run { try Skills.trash(skill) } }
    }

    /// Hands off to Claude: types a skill-creator request into claude's input, without sending it.
    private func createSkill() {
        guard let session, session.claudeRunning else {
            note = ("önce bu sekmede claude'u başlat", false)
            return
        }
        unfocus()
        session.send("\u{15}skill-creator skill'ini kullanarak bu projeye yeni bir skill oluştur: ")
    }

    private func install(_ plugin: MarketPlugin) {
        guard let project, installing == nil else { return }
        if installed.contains(plugin.id) { note = ("\(plugin.name) zaten kurulu", true); return }
        let alert = NSAlert()
        alert.messageText = "\(plugin.name) bu projeye kurulsun mu?"
        alert.informativeText = "\(plugin.id)\n\(project.path)\n\nPlugin'ler bilgisayarında kod çalıştırabilir; güvendiğin kaynaklardan kur."
        alert.addButton(withTitle: "Kur")
        alert.addButton(withTitle: "Vazgeç")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        installing = plugin.id
        note = nil
        Market.install(plugin, project: project) { ok, output in
            MainActor.assumeIsolated {
                let model = PanelModel.shared
                model.installing = nil
                model.note = ok ? ("✓ \(plugin.name) kuruldu · yeni oturumda aktif", true) : (output, false)
                model.reload()
            }
        }
    }

    // MARK: Focus + keys

    func focus() {
        guard project != nil else { return NSSound.beep() }
        market = Market.all() // pick up marketplaces added since launch; search only runs while focused
        focused = true
        if cursor == nil || !items.contains(where: { $0.id == cursor }) { cursor = items.first?.id }
        NSApp.keyWindow?.makeFirstResponder(nil) // terminal stops receiving keys
    }

    func unfocus() {
        focused = false
        searching = false
        if let id = Tabs.shared.selected { Tabs.shared.select(id) } // gives focus back to the terminal
    }

    /// Returns true when the panel used the key.
    func key(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if !mods.isEmpty { return false } // ⌘ shortcuts keep working
        let chars = event.characters ?? ""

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
            // "/" or any letter starts a marketplace search.
            if let c = chars.first, c == "/" || c.isLetter {
                cursor = "search"
                searching = true
                query = c == "/" ? query : String(c)
            }
        }
        return true
    }

    private var current: Item? { items.first { $0.id == cursor } }

    private func move(_ delta: Int) {
        let list = items
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == cursor } ?? -delta
        cursor = list[min(max(i + delta, 0), list.count - 1)].id
    }
}

// MARK: - View

/// Right-hand summary drawn like a TUI: titled boxes, block-character bars, [✓] checkboxes.
struct SidePanel: View {
    @ObservedObject var tabs: Tabs
    @ObservedObject var session: Session
    @ObservedObject private var model = PanelModel.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.focused {
                        Text("↑↓ gez · ⏎ seç · ⌫ sil · / ara · esc çık")
                            .foregroundStyle(Color.black).padding(.horizontal, 4).background(Ansi.cyan)
                    }
                    usage
                    sessionSummary
                    if model.project != nil {
                        skillsBox
                        marketBox
                    }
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
        .background(Color.black)
        .overlay(alignment: .leading) {
            Rectangle().fill(model.focused ? Ansi.cyan : .clear).frame(width: 2) // focus indicator
        }
        .font(Ansi.font)
        .foregroundStyle(Ansi.text)
        .onAppear { model.show(project: session.project, session: session) }
        .onChange(of: session.project) { _, p in model.show(project: p, session: session) }
        // Pick up changes made outside okiTerm (e.g. by Claude itself).
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in model.reload() }
    }

    // MARK: Usage (account-wide)

    private var usage: some View {
        Box("kullanım", color: Ansi.cyan) {
            let s = tabs.account
            if s?.fiveHour == nil && s?.week == nil { Comment("ilk yanıttan sonra görünür") }
            if let five = s?.fiveHour { Gauge(label: "5s", percent: five, resetsAt: s?.fiveHourReset) }
            if let week = s?.week { Gauge(label: "7g", percent: week, resetsAt: s?.weekReset) }
        }
    }

    // MARK: This tab's session

    private var sessionSummary: some View {
        Box("oturum", color: Ansi.magenta) {
            if let s = session.status {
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
                    Text("[ compact ]").foregroundStyle(session.claudeActive ? Ansi.cyan : Ansi.dim)
                }
                if !session.claudeActive { Comment("son oturum · claude kapalı") }
            } else {
                Comment(session.claudeActive ? "veri bekleniyor…" : "bu sekmede claude yok")
            }
        }
    }

    // MARK: Skills

    private var skillsBox: some View {
        Box("skills", color: Ansi.green) {
            HStack(spacing: 0) {
                Text("~/").foregroundStyle(Ansi.dim)
                Text(model.project?.lastPathComponent ?? "").foregroundStyle(Ansi.project(model.project))
                    .lineLimit(1).truncationMode(.middle)
            }
            NavRow(id: "create") { Text("[ + yeni skill oluştur ]").foregroundStyle(Ansi.cyan) }
                .help("Claude'a skill-creator ile yeni skill yazdırır")

            GroupHeader("proje", count: model.skills.count)
            if model.skills.isEmpty { Comment(".claude/skills yok") }
            ForEach(model.skills) { skill in
                NavRow(id: "skill:\(skill.id)") { Check(on: skill.enabled, label: skill.name) }
                    .help(skill.description)
            }

            NavRow(id: "library") {
                GroupHeader("kütüphaneden ekle", count: model.library.count, open: model.showLibrary)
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
                .help(plugin.skills.isEmpty ? "skill yok (MCP/LSP/hook plugin'i)" : plugin.skills.joined(separator: ", "))
            }

            NavRow(id: "user") { GroupHeader("kullanıcı", count: model.user.count, open: model.showUser) }
            if model.showUser {
                ForEach(model.user) { skill in
                    Text("  · \(skill.name)").lineLimit(1).help(skill.description)
                }
            }
            Comment("değişiklik yeni oturumda geçerli")
        }
    }

    // MARK: Marketplace (skill finder)

    private var marketBox: some View {
        Box("marketplace", color: Ansi.yellow) {
            NavRow(id: "search") {
                HStack(spacing: 0) {
                    Text("/ ").foregroundStyle(Ansi.yellow)
                    Text(model.query.isEmpty && !model.searching ? "ara…" : model.query)
                        .foregroundStyle(model.query.isEmpty ? Ansi.dim : Ansi.white)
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
                Comment("+\(model.resultCount - model.results.count) sonuç · aramayı daralt")
            }
        }
    }

    private func tokens(_ n: Double) -> String { n >= 1000 ? String(format: "%.1fk", n / 1000) : "\(Int(n))" }

    private func duration(_ ms: Double) -> String {
        let m = Int(ms / 60000)
        return m >= 60 ? "\(m / 60)sa \(m % 60)dk" : "\(m)dk"
    }
}

// MARK: - TUI building blocks

/// A selectable line: highlighted under the keyboard cursor, clickable with the mouse.
private struct NavRow<Content: View>: View {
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
            model.cursor = id
            model.items.first { $0.id == id }?.action()
        }
    }
}

/// `[✓] name` / `[ ] name` (struck through when off).
private struct Check: View {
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
private struct GroupHeader: View {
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
private struct Box<Content: View>: View {
    let title: String
    let color: Color
    @ViewBuilder let content: Content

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
                    .background(Color.black)
                    .offset(x: 8, y: -9)
            }
            .padding(.top, 8)
    }
}

/// `5s  ██████░░░░░░░░  85%` with the bar colored by level.
private struct Gauge: View {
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

private struct KeyValue: View {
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
private struct Comment: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text("# \(text)").foregroundStyle(Ansi.dim) }
}

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}
