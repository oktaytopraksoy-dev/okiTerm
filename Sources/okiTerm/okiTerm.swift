import AppKit
import Darwin
import SwiftTerm
import SwiftUI
import UserNotifications

@main
struct OkiTermApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage(Lang.key) private var language = "" // menus follow the language

    var body: some Scene {
        // Single window; tabs live inside it (our own tab bar, not macOS window tabs).
        Window("okiTerm", id: "main") {
            ContentView(tabs: .shared)
                .frame(minWidth: 700, minHeight: 400)
                .environment(\.locale, Lang.locale) // relative times ("in 3 hours") follow the UI language
        }
        // No title bar/toolbar: the tab bar is the top of the window, drawn like the rest (TUI text).
        .windowStyle(.hiddenTitleBar)
        .commands {
            // Settings is a modal inside the main window, not a separate window. Its key (⌘, by
            // default, rebindable) is handled by the monitor, like every other shortcut.
            CommandGroup(replacing: .appSettings) {
                Button(L("Ayarlar…", "Settings…")) { Tabs.shared.showSettings.toggle() }
                    .keyboardShortcut(",") // by character, for layouts where "," is not keyCode 43 (Turkish Q); the monitor eats keyCode 43 first
            }
            // Same actions as the shortcuts, for discovery and mouse use. No key equivalents here:
            // keys are handled (and rebound) by AppDelegate's monitor, a menu copy would go stale.
            CommandMenu(L("Eylemler", "Actions")) {
                ForEach(Action.groups.filter { $0 != "düzenleme" }, id: \.self) { group in
                    Section(Action.groupTitle(group)) {
                        ForEach(Action.allCases.filter { $0.group == group }, id: \.self) { action in
                            Button(action.title) {
                                let term = NSApp.keyWindow?.firstResponder as? LocalProcessTerminalView
                                _ = AppDelegate.perform(action, term: term)
                            }
                        }
                    }
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        ClaudeBridge.requestNotifications()
        MainActor.assumeIsolated { AgentCatalog.shared.refresh() }

        // Needed when launched as a bare binary (swift run) instead of a .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSWindow.allowsAutomaticWindowTabbing = false

        // App shortcuts. A local monitor sees keys before the terminal and the menus do,
        // and SwiftTerm's keyDown is not overridable.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { Self.handle(event) ? nil : event }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated { Self.click(event) ? nil : event }
        }
    }

    /// ⌘Q with a coding CLI running in any tab asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let n = Tabs.shared.sessions.filter { $0.runningAgent != nil }.count
            return n == 0 || Tabs.shared.confirm(
                L("\(n) sekmede oturum açık. Çıkılsın mı?", "Sessions are open in \(n) tab(s). Quit?"),
                detail: L("Süren iş durur; oturumlar yeniden açılışta geri gelir.", "Work in progress stops; the sessions come back on the next launch.")) ? .terminateNow : .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Tabs.shared.save() }
    }

    /// Clicking a notification jumps to the tab it came from.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let id = (response.notification.request.content.userInfo["tab"] as? String).flatMap(UUID.init)
        else { return }
        await MainActor.run {
            NSApp.activate(ignoringOtherApps: true)
            Tabs.shared.select(id)
        }
    }

    /// A click outside the open model list closes it (and still does its own job). A double click on the
    /// title strip does what System Settings says: the hidden title bar doesn't do it by itself.
    @MainActor
    private static func click(_ event: NSEvent) -> Bool {
        let tabs = Tabs.shared
        guard let window = event.window, window === tabs.current?.term.window else { return false }
        let at = event.locationInWindow
        let fromTop = CGPoint(x: at.x, y: (window.contentView?.frame.height ?? 0) - at.y)
        if tabs.showModels, !tabs.modelFrames.values.contains(where: { $0.contains(fromTop) }) { tabs.showModels = false }

        guard event.type == .leftMouseDown, event.clickCount == 2, !window.styleMask.contains(.fullScreen),
              at.y >= window.contentLayoutRect.maxY, at.y < window.frame.height - 4, at.x > 72 else { return false } // not the resize edge or the traffic lights
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": window.miniaturize(nil)
        default: window.zoom(nil) // "Fill" and "Maximize"
        }
        return true
    }

    @MainActor
    private static func handle(_ event: NSEvent) -> Bool {
        let tabs = Tabs.shared
        let keymap = Keymap.shared
        let panel = PanelModel.shared

        // Settings window is waiting for a new shortcut: this key press is it.
        if keymap.recording != nil { keymap.record(event); return true }

        // Shortcuts only act in the terminal window (open panels and confirm dialogs keep their keys).
        guard let window = event.window, window === tabs.current?.term.window else { return false }

        if panel.diff != nil { // diff modal: esc closes it, plain keys must not reach the shell
            if event.keyCode == 53 { panel.diff = nil; return true }
            if !event.modifierFlags.contains(.command) { return true }
        }

        // Settings modal: esc closes it, arrows/⏎/⌫ edit rows; plain keys must not reach the shell.
        if tabs.showSettings {
            if event.keyCode == 53 { tabs.showSettings = false; return true }
            if !event.modifierFlags.contains(.command) { keymap.key(event); return true }
        }
        if tabs.showModels, event.keyCode == 53 { tabs.showModels = false; return true }
        let term = window.firstResponder as? LocalProcessTerminalView
        if let term = term as? DropTerminal, replaceInput(term, event) { return true }
        if panel.focused && term != nil { panel.focused = false; panel.adding = false } // a click moved focus back

        if let action = keymap.action(for: event) {
            if event.isARepeat && !action.repeats { return true } // a held toggle would undo itself
            if perform(action, term: term) { return true }
        }
        if panel.focused && panel.key(event) { return true }

        // ⌘A: select only the line being typed, not the whole scrollback.
        if event.keyCode == 0, event.modifierFlags.intersection(Shortcut.relevant) == .command, let term {
            selectInput(term)
            return true
        }

        // ⌘1…⌘9: jump to tab (fixed, keycodes of the number row).
        let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        if event.modifierFlags.intersection(Shortcut.relevant) == .command, let n = digits[event.keyCode] {
            tabs.select(index: n - 1)
            return true
        }
        // ⏎ or a number at an approval prompt answers it; no hook says so until the tool has finished.
        if event.keyCode == 36 || digits[event.keyCode] != nil, let term {
            tabs.sessions.first { $0.term === term }?.answered()
        }
        return false
    }

    /// Selects the typed text: all of claude's input box, or what follows the prompt on the cursor's row.
    /// ⌫ then deletes it and typing replaces it, see replaceInput().
    // ponytail: in a shell one row only; OSC 133 marks would give the whole of a wrapped command.
    @MainActor
    static func selectInput(_ term: LocalProcessTerminalView) {
        let snap = term.terminalStateSnapshot()
        let rows = snap.visibleRows.map { Array($0.text) }
        guard let cursor = snap.visibleRows.firstIndex(where: { $0.row == snap.cursor.row }) else { return NSSound.beep() }
        let ranges = inputRows(cursor: cursor, in: rows).compactMap { r in inputRange(rows[r]).map { (row: r, start: $0.0, end: $0.1) } }
        guard let first = ranges.first, let last = ranges.last else { return NSSound.beep() }
        func cols(_ r: Int) -> [Int] { snap.visibleRows[r].cellWidths.indices.filter { snap.visibleRows[r].cellWidths[$0] != 0 } } // char index → column
        let from = cols(first.row), to = cols(last.row)
        guard first.start < from.count, last.end < to.count else { return NSSound.beep() }
        // ponytail: assumes the view isn't scrolled up
        term.setSelectionRange(start: Position(col: from[first.start], row: snap.viewportRow + snap.visibleRows[first.row].row),
                               end: Position(col: to[last.end] + snap.visibleRows[last.row].cellWidths[to[last.end]],
                                             row: snap.viewportRow + snap.visibleRows[last.row].row))
        (term as? DropTerminal)?.inputSelected = last.row - first.row + 1
    }

    /// The key after ⌘A: ⌫ empties the input, a character or ⌘V empties it and goes on to take its place.
    /// True when the key is used up.
    @MainActor
    private static func replaceInput(_ term: DropTerminal, _ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(Shortcut.relevant)
        if mods == .command, event.keyCode == 8 { return false } // ⌘C keeps the selection
        let rows = term.inputSelected
        term.inputSelected = 0
        guard rows > 0, term.selectionActive else { return false }
        let delete = event.keyCode == 51 || event.keyCode == 117
        let types = mods.subtracting([.shift, .option]).isEmpty && isText(event.characters ?? "")
        guard delete || types || (mods == .command && event.keyCode == 9) else { return false }
        term.selectNone()
        // To the end of the line, then delete back and forward; claude takes one line, then one line break, per key.
        term.send([0x05] + Array(repeating: 0x15, count: rows * 2) + Array(repeating: 0x0B, count: rows * 2))
        return delete
    }

    /// Columns of the typed text on a row: after the first prompt marker, box borders trimmed.
    static func inputRange(_ chars: [Character]) -> (Int, Int)? {
        let text = String(chars)
        let markers = ["❯ ", "> ", "% ", "$ ", "# ", "➜ "]
        let afterPrompt = markers.compactMap { text.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
            .map { text.distance(from: text.startIndex, to: $0.upperBound) } ?? 0
        let blank: (Character) -> Bool = { $0 == " " || $0 == "│" || $0 == "\u{0}" }
        guard let start = chars.indices.dropFirst(afterPrompt).first(where: { !blank(chars[$0]) }),
              let end = chars.indices.last(where: { !blank(chars[$0]) }) else { return nil }
        return (start, end)
    }

    /// Returns false when the action doesn't apply right now, so the key goes on to its usual target.
    @MainActor
    static func perform(_ action: Action, term: LocalProcessTerminalView?) -> Bool {
        let tabs = Tabs.shared
        let panel = PanelModel.shared
        if let bytes = action.terminalBytes {
            guard let term else { return false }
            term.send(bytes)
            return true
        }
        switch action {
        case .newTab: tabs.add()
        case .closeTab: tabs.closeCurrent()
        case .nextTab: tabs.step(1)
        case .prevTab: tabs.step(-1)
        case .splitRight: tabs.split(stacked: false)
        case .splitDown: tabs.split(stacked: true)
        case .joinTabs: return tabs.toggleJoin()
        case .toggleStream:
            UserDefaults.standard.set(!StreamMode.on, forKey: StreamMode.key)
            tabs.objectWillChange.send()
            panel.objectWillChange.send()
            tabs.sessions.forEach { $0.objectWillChange.send() }
        case .focusPanel: panel.focus(.panel)
        case .toggleTodo: panel.toggleTodo()
        case .settings: tabs.showSettings.toggle()
        case .focusTerminal: if panel.focused { panel.unfocus() }
        case .togglePanel, .toggleEye:
            let key = action == .togglePanel ? "showPanel" : "showEye" // same keys as the @AppStorage
            let d = UserDefaults.standard
            d.set(!(d.object(forKey: key) as? Bool ?? true), forKey: key)
        case .startClaude: tabs.startAgent()
        case .openFolder: tabs.openFolder()
        case .fontBigger: Theme.zoom(1, terms: tabs.sessions.map(\.term))
        case .fontSmaller: Theme.zoom(-1, terms: tabs.sessions.map(\.term))
        case .fontReset: Theme.zoom(nil, terms: tabs.sessions.map(\.term))
        case .find:
            if tabs.showFind { tabs.current?.term.clearSearch() } // ⌘F again closes, like esc
            tabs.showFind.toggle()
            if tabs.showFind { panel.focused = false; panel.searching = false; panel.adding = false }
        case .clearScreen:
            // Like Terminal.app: drop scrollback, then Ctrl+L so the shell/claude redraws clean.
            guard let term = tabs.current?.term else { return false }
            term.feed(text: "\u{1B}[H\u{1B}[2J\u{1B}[3J") // home, clear screen, drop scrollback
            term.send([0x0C])
        default: return false
        }
        return true
    }

}

// MARK: - Tabs

@MainActor
final class Tabs: ObservableObject {
    static let shared = Tabs()

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var selected: Session.ID?
    @Published private(set) var account: ClaudeStatus? // current tab's Claude account, see pickAccount()
    @Published var showSettings = false
    @Published var showFind = false
    @Published var showModels = false // the model list under its chip
    var modelFrames: [String: CGRect] = [:] // chip and list, from the window's top left: a click elsewhere closes the list

    var current: Session? { sessions.first { $0.id == selected } }

    /// Tabs shown side by side (or stacked). Every pane is still a tab of its own.
    /// ponytail: one direction and equal sizes per split; nested splits and draggable dividers need a tree.
    struct Split { var ids: [Session.ID]; var stacked: Bool }
    @Published private(set) var splits: [Split] = []

    func split(of id: Session.ID?) -> Split? { splits.first { s in id.map(s.ids.contains) ?? false } }
    /// Tabs on screen: the selected one and the panes it shares the window with.
    var visible: [Session.ID] { split(of: selected)?.ids ?? selected.map { [$0] } ?? [] }

    /// New tab in the same folder, next to (or below) the current one.
    func split(stacked: Bool) {
        guard let from = selected else { return }
        let new = add().id
        if let i = splits.firstIndex(where: { $0.ids.contains(from) }), let at = splits[i].ids.firstIndex(of: from) {
            splits[i].ids.insert(new, at: at + 1)
            splits[i].stacked = stacked
        } else {
            splits.append(Split(ids: [from, new], stacked: stacked))
        }
    }

    /// Puts every open tab of the current project on screen together; again takes them apart.
    /// False when the project has no other tab.
    func toggleJoin() -> Bool {
        guard let current else { return false }
        let old = split(of: current.id)?.ids ?? []
        let ids = sessions.filter { s in
            s.id == current.id || old.contains(s.id) || (s.project != nil && s.project == current.project)
        }.map(\.id)
        guard ids.count > 1 else { return false }
        var next = splits
        for i in next.indices { next[i].ids.removeAll(where: ids.contains) }
        next.removeAll { $0.ids.count < 2 }
        if old.count < ids.count { next.append(Split(ids: ids, stacked: false)) }
        splits = next
        return true
    }

    /// The clicked terminal becomes the current tab.
    func focus(_ term: LocalProcessTerminalView) {
        if let s = sessions.first(where: { $0.term === term }), s.id != selected { selected = s.id }
    }

    private init() {
        Extensions.install()
        Theme.custom = Extensions.loadThemes().schemes
        ClaudeBridge.install() // before the first shell: its startup files are in there
        // Reopen last run's tabs in their folders (folders that are gone are skipped), claude sessions included.
        let d = UserDefaults.standard
        let saved = d.data(forKey: "tabs").flatMap { try? JSONDecoder().decode([SavedTab].self, from: $0) }
            ?? (d.stringArray(forKey: "tabDirs") ?? []).map { SavedTab(dir: $0) } // versions before 0.2
        var groups: [Int: Split] = [:]
        for tab in saved where FileManager.default.fileExists(atPath: tab.dir) {
            let session = add(directory: tab.dir)
            if let resume = tab.resume { session.resume(resume) }
            if let n = tab.split { groups[n, default: Split(ids: [], stacked: tab.stacked ?? false)].ids.append(session.id) }
        }
        splits = groups.values.filter { $0.ids.count > 1 }
        if sessions.isEmpty { add() } else { select(index: d.integer(forKey: "tabSelected")) }
        // Session files (status, hook events, transcripts) are read when they change.
        let paths = [ClaudeBridge.stateDir.path] + agentCLIs.flatMap(\.watched)
        watcher = FileWatcher(paths, latency: 0.2) { changed in
            // SQLite's shared memory file changes when we read the database too.
            guard changed.contains(where: { !$0.hasSuffix("-shm") }) else { return }
            MainActor.assumeIsolated { Tabs.shared.tick(files: true) }
        }
        // What the shells are doing has no event to wait for: which program is in front, in which
        // folder. Two system calls per tab. Files are read here twice a minute only, for what goes stale by
        // time alone (a limit that has reset, a silent subagent) and folders created after launch.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let tabs = Tabs.shared
                tabs.seconds += 1
                let slow = tabs.seconds % 30 == 0
                tabs.tick(files: slow)
                if slow { PanelModel.shared.reload() }
            }
        }
    }
    private var watcher: FileWatcher?
    private var seconds = 0

    private func tick(files: Bool) {
        func look() -> [String] { sessions.map { "\($0.project?.path ?? "")|\($0.model ?? "")|\($0.agent.id)|\($0.agentActive)" } }
        let before = look()
        for s in sessions {
            let project = s.project
            s.poll(focused: NSApp.isActive && visible.contains(s.id), selected: s.id == selected, files: files)
            if s.project != project { regroup(s) }
        }
        if files {
            account = pickAccount()
            offerCodexIfNearLimit()
        }
        save() // every tick, so a crash loses nothing either
        if look() != before { objectWillChange.send() } // regroup tab bar / refresh model picker
    }

    /// Sessions of `agent` other tabs are in, and whether one of those tabs is in the same folder.
    func others(than session: Session, agent: String, folder: String) -> (taken: Set<String>, shared: Bool) {
        let rest = sessions.filter { $0 !== session && $0.active?.id == agent }
        return (Set(rest.compactMap(\.agentSession)), rest.contains { $0.folder == folder })
    }

    /// A tab that moved into a project open in other tabs jumps next to them, so the bar groups it.
    func regroup(_ moved: Session) {
        guard let project = moved.project,
              let anchor = sessions.lastIndex(where: { $0 !== moved && $0.project == project }),
              let from = sessions.firstIndex(where: { $0 === moved }),
              from != anchor + 1 else { return }
        withAnimation(.snappy(duration: 0.2)) {
            sessions.remove(at: from)
            sessions.insert(moved, at: from < anchor ? anchor : anchor + 1)
        }
    }

    /// New tab opens right after the current one, in the same folder (so project tabs stay together).
    @discardableResult
    func add(directory: String? = nil) -> Session {
        let session = Session(directory: directory ?? current?.directory) { [weak self] in self?.remove($0) }
        let index = sessions.firstIndex { $0.id == selected }.map { $0 + 1 } ?? sessions.count
        withAnimation(.snappy(duration: 0.2)) { sessions.insert(session, at: index) }
        select(session.id)
        return session
    }

    /// At the shell prompt cd's there; inside a coding CLI (where cd would be sent as a prompt) opens a new tab there.
    func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard let session = current, panel.runModal() == .OK, let url = panel.url else { return }
        if session.runningAgent != nil { add(directory: url.path); return }
        session.send("cd '" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'\r")
    }

    /// Starts the tab's CLI here, or in a new tab in the same folder if one is running already.
    func startAgent() {
        if let current, current.runningAgent != nil {
            let agent = current.agent
            add().agent = agent
        }
        current?.startAgent()
    }

    /// Claude limit near: new tab in the last Claude session's folder, which summarizes that session
    /// and starts OpenAI's Codex CLI with the summary (see ClaudeBridge handoff.sh).
    func startCodex() {
        let s = account
        add(directory: s?.cwd)
        // PTY buffers the line until the shell prompt is up.
        let dir = ClaudeBridge.configDir(of: s?.transcriptPath)
        current?.send(s?.sessionId.map { "sh \(shellEscape(ClaudeBridge.handoffScript)) \($0) \(shellEscape(dir))\r" } ?? "codex\r")
    }

    /// Config dir of the account the last Claude session did NOT run on, if that account is logged in.
    var otherAccount: (dir: String, email: String)? {
        guard let t = account?.transcriptPath, let dir = ClaudeBridge.otherConfigDir(of: t),
              let email = ClaudeBridge.email(configDir: dir) else { return nil }
        return (dir, email)
    }

    /// New tab resuming the last Claude session, whole context included, on the other account.
    func continueOnOtherAccount() {
        guard let t = account?.transcriptPath, FileManager.default.fileExists(atPath: t),
              let other = otherAccount else { return NSSound.beep() }
        add(directory: account?.cwd)
        current?.send("sh \(shellEscape(ClaudeBridge.switchScript)) \(shellEscape(t)) \(shellEscape(other.dir))\r")
    }

    /// New tab running claude on the second account; first run asks to log in (or type /login).
    func loginSecondAccount() {
        add()
        current?.send("CLAUDE_CONFIG_DIR=\(shellEscape(ClaudeBridge.secondConfigDir)) claude\r")
    }

    /// The account the panel, the %85 alert, Codex and "continue on" work with: the current tab's
    /// Claude session. last.json is the newest status of any tab, so it wins when it is the same
    /// account (fresher usage numbers); with two accounts running it alone made the panel flip.
    private func pickAccount() -> ClaudeStatus? {
        let last = ClaudeStatus.load(ClaudeBridge.lastStatusURL)
        guard let mine = current?.claudeStatus else { return last }
        guard let last else { return mine }
        return ClaudeBridge.configDir(of: mine.transcriptPath) == ClaudeBridge.configDir(of: last.transcriptPath) ? last : mine
    }

    /// Asks once per usage window (keyed by its reset time) and account when it passes 85%.
    private func offerCodexIfNearLimit() {
        let key = "codexOffered:" + ClaudeBridge.configDir(of: account?.transcriptPath)
        guard let near = account?.nearLimit,
              UserDefaults.standard.object(forKey: key) as? Double != near.reset else { return }
        UserDefaults.standard.set(near.reset, forKey: key)
        DispatchQueue.main.async { [self] in // not inside the timer callback
            let other = otherAccount
            let email = other.map { StreamMode.hide($0.email, as: L("diğer", "the other")) } ?? ""
            let alert = NSAlert()
            alert.messageText = L("Claude kullanımı %\(Int(near.percent))", "Claude usage \(Int(near.percent))%")
            alert.informativeText = (other != nil ? L("Oturum tüm bağlamıyla \(email) hesabında sürdürülebilir, ", "The session can continue with its full context on \(email) account, ") : "")
                + L("ya da özetlenip yeni sekmede Codex'e aktarılabilir.", "or be summarized and handed to Codex in a new tab.")
            if other != nil { alert.addButton(withTitle: L("\(email) ile devam et", "Continue on \(email)")) }
            alert.addButton(withTitle: L("Codex'e geç", "Switch to Codex"))
            alert.addButton(withTitle: L("Sonra", "Later"))
            let picked = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            switch (other != nil, picked) {
            case (true, 0): continueOnOtherAccount()
            case (true, 1), (false, 0): startCodex()
            default: break
            }
        }
    }

    /// Called every second and on quit (shells are still alive then, so each tab's folder is known).
    func save() {
        let d = UserDefaults.standard
        let tabs = sessions.compactMap { s -> SavedTab? in
            let resume = s.resumeInfo
            // the CLIs find a session by the folder it was started in.
            guard let dir = (resume != nil ? s.status?.projectDir : nil) ?? s.directory else { return nil }
            let group = splits.firstIndex { $0.ids.contains(s.id) }
            return SavedTab(dir: dir, resume: resume, split: group, stacked: group.map { splits[$0].stacked })
        }
        let index = sessions.firstIndex { $0.id == selected } ?? 0
        if d.integer(forKey: "tabSelected") != index { d.set(index, forKey: "tabSelected") }
        guard tabs != savedTabs, let data = try? JSONEncoder().encode(tabs) else { return }
        savedTabs = tabs
        d.set(data, forKey: "tabs")
    }
    private var savedTabs: [SavedTab]?

    func closeCurrent() {
        if let current { close(current) }
    }

    func close(_ session: Session) {
        if let cli = session.runningAgent, !confirm(L("Bu sekmede \(cli.id) çalışıyor. Kapatılsın mı?", "\(cli.name) is running in this tab. Close it?")) { return }
        remove(session) // first, so the terminate callback finds nothing to remove
        session.term.terminate()
    }

    /// Called on close and when the shell exits by itself (`exit`).
    private func remove(_ session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        withAnimation(.snappy(duration: 0.2)) { _ = sessions.remove(at: index) }
        try? FileManager.default.removeItem(at: ClaudeBridge.statusURL(session.id))
        let mates = split(of: session.id)?.ids.filter { $0 != session.id } ?? []
        for i in splits.indices { splits[i].ids.removeAll { $0 == session.id } }
        splits.removeAll { $0.ids.count < 2 }
        if sessions.isEmpty { return NSApp.terminate(nil) }
        // Focus stays in the split if there was one.
        if selected == session.id { select(mates.last ?? sessions[min(index, sessions.count - 1)].id) }
    }

    /// Asks before killing a running session. True = go ahead.
    func confirm(_ message: String, detail: String? = nil) -> Bool {
        termConfirm(message, detail: detail ?? L("Oturum sonlanır, yarım kalan iş kaybolur.", "The session ends and unfinished work is lost."), ok: L("Kapat", "Close"))
    }

    func select(_ id: Session.ID) {
        selected = id
        // Next runloop: the view is unhidden by then and can take focus.
        DispatchQueue.main.async { [weak self] in
            guard let term = self?.current?.term else { return }
            term.window?.makeFirstResponder(term)
            // Black title bar to match the terminal. ponytail: set here since select() always runs
            // once the window exists; idempotent.
            term.window?.backgroundColor = Theme.background
            term.window?.titlebarAppearsTransparent = true
        }
    }

    func select(index: Int) {
        if sessions.indices.contains(index) { select(sessions[index].id) }
    }

    func step(_ delta: Int) {
        guard let i = sessions.firstIndex(where: { $0.id == selected }) else { return }
        select(sessions[(i + delta + sessions.count) % sessions.count].id)
    }
}

// MARK: - Session (one tab = one shell)

@MainActor
final class Session: ObservableObject, Identifiable {
    let id = UUID()
    let term: LocalProcessTerminalView = DropTerminal(frame: .zero)
    @Published var title = "zsh"
    @Published private(set) var status: ClaudeStatus?
    @Published private(set) var active: (any AgentCLI)? // CLI running here; refreshed by poll(), drives the UI
    var agentActive: Bool { active != nil }
    var claudeActive: Bool { active?.id == "claude" }
    private(set) var agentSession: String? // session ID of a CLI other than claude
    private var agentFile = (path: "", date: Date.distantPast)
    private var agentSince = Date()        // when that CLI was started
    private var lastAgent = "claude"       // whose numbers `status` holds
    var claudeStatus: ClaudeStatus? { lastAgent == "claude" ? status : nil }
    @Published private(set) var project: URL?          // project folder of the tab's current dir
    @Published private(set) var attention = false    // Claude finished or is waiting for you
    @Published private(set) var state = ClaudeState.none
    @Published private(set) var agents: (running: [Subagent], finished: Int) = ([], 0) // current tab only
    private var stateSince = Date()
    @Published private(set) var folder: String?        // current dir, shown in the tab bar
    private let delegate = Delegate() // processDelegate is weak, keep it alive here

    init(directory: String? = nil, onExit: @escaping (Session) -> Void) {
        delegate.session = self
        delegate.onExit = onExit
        term.processDelegate = delegate
        Theme.apply(to: term)
        term.optionAsMetaKey = true

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "okiTerm"
        env["OKITERM_TAB"] = id.uuidString
        env["OKITERM_USER_STATUSLINE"] = ClaudeBridge.userStatusLine
        // zsh reads its startup files from ~/.okiterm/zsh first (see ClaudeBridge.install).
        env["OKITERM_USER_ZDOTDIR"] = env["ZDOTDIR"] ?? home.path
        env["ZDOTDIR"] = ClaudeBridge.dir.appendingPathComponent("zsh").path
        let shell = env["SHELL"] ?? "/bin/zsh"
        // Login shell so PATH from the user's profile is loaded (Finder launches get a bare PATH).
        // Each shell also gets a `claude` wrapper that adds okiTerm's --settings (see ClaudeBridge).
        let args: [String] = switch (shell as NSString).lastPathComponent {
        case "bash": ["--rcfile", ClaudeBridge.dir.appendingPathComponent("bashrc").path, "-i"]
        case "fish": ["-l", "-C", "function claude; command claude --settings ~/.okiterm/claude-settings.json $argv; end"]
        default: ["-l"]
        }
        term.startProcess(
            executable: shell,
            args: args,
            environment: env.map { "\($0.key)=\($0.value)" },
            // A leading "-" in argv0 makes bash a login shell, which skips --rcfile.
            execName: (args.first == "--rcfile" ? "" : "-") + (shell as NSString).lastPathComponent,
            currentDirectory: directory ?? home.path
        )
    }

    func send(_ text: String) { term.send(txt: text) }

    /// Title for okiTerm's own UI: the CLI names it after the task, so stream mode hides it.
    var shownTitle: String { StreamMode.hide(title, as: active?.id ?? "zsh") }

    // MARK: Reopening the session after a relaunch

    private var pendingResume: SavedTab.Resume? // asked for, the CLI hasn't reported a session yet

    func resume(_ saved: SavedTab.Resume) {
        guard let command = saved.command else { return }
        pendingResume = saved
        if let cli = agentCLI(saved.agent) { agent = cli; agentSession = saved.session }
        send(command + "\r") // the PTY buffers it until the shell prompt is up
    }

    /// The session to bring back next time, if one is running here now.
    var resumeInfo: SavedTab.Resume? {
        let running = runningAgent
        if let running, running.id != "claude" {
            guard running.id == lastAgent, let agentSession, status != nil else { return pendingResume }
            return SavedTab.Resume(transcript: "", model: status?.modelID, agent: running.id, session: agentSession)
        }
        guard running != nil, lastAgent == "claude", let t = status?.transcriptPath, status?.sessionId != nil else { return pendingResume }
        return SavedTab.Resume(transcript: t, model: status?.modelID)
    }

    /// The approval prompt got its answer: claude goes on.
    func answered() {
        guard state == .needsYou else { return }
        state = .working
        stateSince = Date()
    }

    /// Asks the PTY which process is in the foreground, so we always know if a CLI is
    /// really running (it may have exited with /exit or Ctrl+C).
    var runningAgent: (any AgentCLI)? { foregroundPid.flatMap(agentCLI(of:)) }
    var claudeRunning: Bool { runningAgent?.id == "claude" }

    /// Process group in the terminal's foreground: the shell, or whatever it is running.
    private var foregroundPid: pid_t? {
        guard let fd = term.process?.childfd, fd >= 0 else { return nil }
        let pgid = tcgetpgrp(fd)
        return pgid > 0 ? pgid : nil
    }

    /// Current folder of whatever runs in the foreground (shell or CLI).
    var directory: String? { foregroundPid.flatMap(cwd(of:)) }

    /// The CLI this tab starts. New tabs get the last one picked anywhere.
    var agent: any AgentCLI = agentCLI(UserDefaults.standard.string(forKey: "agent")) ?? ClaudeCLI()

    func pick(_ cli: any AgentCLI) {
        agent = cli
        UserDefaults.standard.set(cli.id, forKey: "agent")
    }

    /// This tab's model and effort per CLI; new tabs start with the last ones picked. nil = the CLI's default.
    private var models: [String: String] = [:]
    private var efforts: [String: String] = [:]
    private var seenModel: String? // last model reported, to spot a `/model` typed by hand
    private static func key(_ name: String, _ cli: String) -> String { cli == "claude" ? name : "\(name).\(cli)" }

    var model: String? {
        if let mine = models[agent.id] { return mine }
        let list = AgentCatalog.shared.models[agent.id] ?? []
        let last = UserDefaults.standard.string(forKey: Self.key("model", agent.id))
        if let last, list.isEmpty || list.contains(where: { $0.id == last }) { return last } // else retired
        return agent.id == "claude" ? list.first?.id : nil
    }
    var effort: String? { efforts[agent.id] ?? UserDefaults.standard.string(forKey: Self.key("effort", agent.id)) }

    func startAgent() {
        if runningAgent != nil { return NSSound.beep() }
        send(agent.start(model: model, effort: effort) + "\r") // the shell's `claude` wrapper adds okiTerm's --settings
    }

    /// Claude switches in place; the others take it from the next start (their /model opens a list of their own).
    func switchEffort(_ effort: String) {
        efforts[agent.id] = effort
        UserDefaults.standard.set(effort, forKey: Self.key("effort", agent.id))
        if claudeRunning { runSlash("/effort \(effort)") }
    }

    func switchModel(_ model: String?) {
        models[agent.id] = model
        UserDefaults.standard.set(model, forKey: Self.key("model", agent.id))
        if claudeRunning, let model { send("/model \(model)\r") }
    }

    /// Runs a slash command in the CLI. Ctrl+U first clears a half-typed line so it isn't glued on.
    func runSlash(_ command: String) {
        guard runningAgent != nil else { return NSSound.beep() }
        send("\u{15}\(command)\r")
    }

    /// Called every second for what runs here, and with `files` when a session file has changed.
    func poll(focused: Bool, selected: Bool, files: Bool) {
        let pid = foregroundPid
        let running = pid.flatMap(agentCLI(of:))
        let here = pid.flatMap(cwd(of:))
        if here != folder { folder = here }
        if focused, attention { attention = false }

        let changed = running?.id != active?.id
        if changed {
            if running == nil { pendingResume = nil } // closed by the user
            if active != nil || agentSession != pendingResume?.session { agentSession = nil }
            agentFile = ("", .distantPast)
            active = running
            if let running, let pid {
                agent = running // typed by hand: the bar follows
                lastAgent = running.id
                agentSince = startTime(of: pid) ?? Date()
                status = nil
            }
        }
        defer {
            let root = ((running != nil ? status?.projectDir : nil) ?? here).map(projectRoot)
            if root != project { project = root }
        }
        let written = running != nil && !agentFile.path.isEmpty && modified(agentFile.path) != agentFile.date
        guard files || changed || written else { return }

        if let running, running.id != "claude" {
            follow(running, folder: here ?? "", focused: focused)
        } else if lastAgent == "claude" {
            // Kept after claude exits, so the summary still shows the last session's numbers.
            status = ClaudeStatus.load(ClaudeBridge.statusURL(id))
            if running != nil, let t = status?.transcriptPath { agentFile = (t, modified(t)) } // esc shows only there
        }
        if running != nil, status != nil { pendingResume = nil }
        // Only on a change the CLI reports, so a pick in the picker isn't undone before it catches up.
        if running != nil, let reported = status?.modelID, reported != seenModel {
            seenModel = reported
            models[lastAgent] = String(reported.prefix { $0 != "[" }) // without claude's "[1m]"
        }

        guard running == nil || running?.id == "claude" else { return }
        let events = ClaudeEvent.take(id)
        update(events, running: running != nil)
        let live = selected && running != nil ? status?.transcriptPath.map { Subagent.scan(transcript: $0) } : nil
        if (live?.running ?? []) != agents.running || (live?.finished ?? 0) != agents.finished { agents = live ?? ([], 0) }

        guard !focused, state != .working, let event = events.last(where: {
            $0.hookEventName == "Stop" || ($0.hookEventName == "Notification" && $0.notificationType != "auth_success")
        }) else { return }
        attention = true
        let waiting = event.hookEventName == "Notification"
        ClaudeBridge.notify(
            tab: id,
            title: waiting ? L("Claude seni bekliyor", "Claude is waiting for you") : L("Claude bitirdi", "Claude finished"),
            body: shownTitle + (waiting ? " — \(event.message ?? "")" : "")
        )
    }

    /// A CLI without hooks: its session file says what it is doing.
    private func follow(_ cli: any AgentCLI, folder: String, focused: Bool) {
        // A second of slack: clocks in the files and the kernel's start time differ slightly.
        var all = cli.sessions(cwd: folder, since: agentSince - 1)
        if let bound = agentSession, !all.contains(where: { $0.id == bound }) { // resumed, nothing asked yet
            all += cli.sessions(cwd: folder, since: .distantPast).filter { $0.id == bound }
        }
        let others = Tabs.shared.others(than: self, agent: cli.id, folder: folder)
        let found = pickSession(all, bound: agentSession, taken: others.taken, shared: others.shared)
        if let found { agentSession = found.id; status = found.status; agentFile = (found.file, modified(found.file)) }
        // A turn left open by an earlier run isn't being worked on.
        let new = found.map { $0.updated < agentSince - 1 ? .yourTurn : $0.state } ?? .yourTurn
        let finished = state == .working && new == .yourTurn
        if new != state { state = new }
        if !agents.running.isEmpty || agents.finished > 0 { agents = ([], 0) }
        guard finished, !focused else { return }
        attention = true
        ClaudeBridge.notify(tab: id, title: L("\(cli.name) bitirdi", "\(cli.name) finished"), body: shownTitle)
    }

    private func update(_ events: [ClaudeEvent], running: Bool) {
        var new = running ? state : .none
        if running {
            for e in events {
                new = new.after(e)
                if e.agentId == nil { stateSince = e.at ?? Date() }
            }
            if new == .none { new = .yourTurn } // just started
            if new == .working || new == .needsYou, let t = status?.transcriptPath, interrupted(t, since: stateSince) { new = .yourTurn }
        }
        if new != state { state = new }
    }

    final class Delegate: NSObject, LocalProcessTerminalViewDelegate {
        weak var session: Session?
        var onExit: ((Session) -> Void)?

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
            Task { @MainActor in
                if !title.isEmpty { self.session?.title = title }
            }
        }

        func processTerminated(source: TerminalView, exitCode: Int32?) {
            Task { @MainActor in
                guard let session = self.session else { return }
                try? FileManager.default.removeItem(at: ClaudeBridge.statusURL(session.id))
                self.onExit?(session)
            }
        }
    }
}

// MARK: - Views

struct ContentView: View {
    @ObservedObject var tabs: Tabs
    @AppStorage("showPanel") private var showPanel = true
    @AppStorage("showEye") private var showEye = true
    @AppStorage("eyeColor") private var eyeColor = 1
    @AppStorage("eyeStyle") private var eyeStyle = ""
    @AppStorage("hideEyeInClaude") private var hideEyeInClaude = true
    @AppStorage("theme") private var theme = "" // redraws everything, light/dark included
    @ObservedObject private var panel = PanelModel.shared
    @AppStorage(Lang.key) private var language = ""

    var body: some View {
        HStack(spacing: 0) {
            if panel.showTodo, let current = tabs.current {
                TodoPanel(session: current)
                    .id(current.id)
                    .transition(.move(edge: .leading))
                Rectangle().fill(Ansi.line).frame(width: 1)
            }
            VStack(spacing: 0) {
                TabBar(tabs: tabs, showPanel: $showPanel)
                    .zIndex(1) // model list drops over the terminal
                // greg's live eye on its own strip, in place of the ~/.zshrc banner (skipped in okiTerm).
                if eyeVisible {
                    HStack {
                        GregView(colorIndex: eyeColor, style: eyeStyle).fixedSize().background(Color.black) // drawn for black, light themes too
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Ansi.bg)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        // All terminals stay mounted so their shells keep running; only the selected one
                        // and its split mates show. Hidden ones keep their size, so switching never reflows.
                        ForEach(tabs.sessions) { session in
                            let shown = tabs.visible.contains(session.id)
                            let pane = pane(of: session.id, in: geo.size)
                            TerminalHost(term: session.term)
                                .frame(width: pane.width, height: pane.height)
                                .padding(.top, pane.minY - pane.slot.minY)
                                .overlay(alignment: .top) {
                                    if pane.split { // cyan line over the pane that has the keys
                                        Rectangle().fill(session.id == tabs.selected ? Ansi.cyan : Ansi.line).frame(height: 2)
                                    }
                                }
                                .offset(x: pane.slot.minX, y: pane.slot.minY)
                                .opacity(shown ? 1 : 0)
                                .allowsHitTesting(shown)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if tabs.showFind, let term = tabs.current?.term {
                        FindBar(term: term).id(ObjectIdentifier(term)).padding(10).transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.15), value: tabs.showFind)
            }
            .animation(.snappy(duration: 0.25), value: eyeVisible)
            .clipped()
            if showPanel, let current = tabs.current {
                Rectangle().fill(Ansi.line).frame(width: 1)
                SidePanel(tabs: tabs, session: current)
                    .id(current.id)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.snappy(duration: 0.2), value: showPanel)
        .animation(.snappy(duration: 0.2), value: panel.showTodo)
        .overlay {
            if let diff = panel.diff {
                ZStack {
                    Color.black.opacity(0.6).onTapGesture { panel.diff = nil }
                    DiffView(diff: diff) { panel.diff = nil }.padding(40)
                }
                .transition(.opacity)
            }
        }
        .overlay {
            if tabs.showSettings {
                ZStack {
                    Color.black.opacity(0.6).onTapGesture { tabs.showSettings = false }
                    KeyboardSettings().padding(24)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: tabs.showSettings)
        .fontDesign(.monospaced) // panel and tabs use the terminal's font family
        .background(Ansi.bg)
        .preferredColorScheme(Theme.current.light ? .light : .dark)
        .navigationTitle(tabs.current?.shownTitle ?? "okiTerm")
    }
}

extension ContentView {
    /// Where a tab's terminal goes: the whole area, or its share of the split (1pt gap, 2pt focus line).
    func pane(of id: Session.ID, in size: CGSize) -> (slot: CGRect, minY: CGFloat, width: CGFloat, height: CGFloat, split: Bool) {
        guard let split = tabs.split(of: id), let i = split.ids.firstIndex(of: id) else {
            return (CGRect(origin: .zero, size: size), 0, size.width, size.height, false)
        }
        let line: CGFloat = 2
        let slot = paneSlot(i, of: split.ids.count, stacked: split.stacked, in: size)
        return (slot, slot.minY + line, slot.width, max(slot.height - line, 1), true)
    }

    /// Eye shows unless turned off, or (with the setting on) a CLI is running in this tab.
    var eyeVisible: Bool {
        showEye && !(hideEyeInClaude && tabs.current?.agentActive == true)
    }
}

struct TabBar: View {
    @ObservedObject var tabs: Tabs
    @Binding var showPanel: Bool
    @ObservedObject private var panel = PanelModel.shared
    @AppStorage(Lang.key) private var language = ""

    /// Neighbouring tabs in the same project form one run; runs of 2+ are drawn as a group.
    fileprivate struct Run: Identifiable {
        let project: URL?
        var items: [(index: Int, session: Session)]
        var id: Session.ID { items[0].session.id }
        var grouped: Bool { project != nil && items.count > 1 }
    }

    private var runs: [Run] {
        var out: [Run] = []
        for (i, s) in tabs.sessions.enumerated() {
            if let last = out.last, last.project != nil, last.project == s.project {
                out[out.count - 1].items.append((i, s))
            } else {
                out.append(Run(project: s.project, items: [(i, s)]))
            }
        }
        return out
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(runs) { run in RunView(run: run, tabs: tabs) }
                }
                .padding(.horizontal, 4)
                .animation(.snappy(duration: 0.2), value: runs.map(\.items.count))
            }
            BarButton("+", Ansi.green, help: L("Yeni sekme · aynı klasörde açılır", "New tab · opens in the same folder"), .newTab) { tabs.add() }
                .padding(.leading, 4)
            Spacer(minLength: 8) // empty bar space drags the window (no title bar)
            if let session = tabs.current { FolderLabel(session: session) }
            Spacer(minLength: 8)
            if StreamMode.on {
                BarButton(L("yayın", "stream"), Ansi.red, help: L("Yayın modu açık: mail, proje adı ve yollar gizli; kapat", "Stream mode is on: emails, project names and paths hidden; turn off"), .toggleStream) {
                    _ = AppDelegate.perform(.toggleStream, term: nil)
                }
            }
            // Shows and sets the current tab's model (each tab keeps its own).
            ModelPicker(tabs: tabs)
            BarButton(L("klasör", "folder"), Ansi.text, help: L("Klasör aç (CLI içindeyken yeni sekmede)", "Open folder (in a new tab while a CLI runs)"), .openFolder) { tabs.openFolder() }
            let cli = tabs.current?.agent ?? ClaudeCLI()
            BarButton(cli.id, Ansi.magenta, help: L("\(cli.name) başlat (çalışan varsa yeni sekmede)", "Start \(cli.name) (in a new tab if one is running)"), .startClaude) { tabs.startAgent() }
            BarButton("todo", panel.showTodo ? Ansi.red : Ansi.dim, help: L("Todo çekmecesi", "Todo drawer"), .toggleTodo) { panel.toggleTodo() }
            BarButton("panel", showPanel ? Ansi.cyan : Ansi.dim, help: L("Sağ panel", "Side panel"), .togglePanel) { showPanel.toggle() }
            BarButton("⚙", Ansi.text, help: L("Ayarlar", "Settings"), .settings) { tabs.showSettings.toggle() }
                .padding(.trailing, 6)
        }
        .font(Ansi.font)
        .padding(.leading, 72) // traffic lights sit over the bar's left end
        .frame(height: 32)
        .background(Ansi.bg)
        .overlay(alignment: .bottom) { Rectangle().fill(Ansi.line).frame(height: 1) }
    }
}

/// `[label]` text button in the tab bar; tooltip shows its current shortcut.
private struct BarButton: View {
    let label: String, color: SwiftUI.Color, help: String, action: Action, run: () -> Void
    @State private var hover = false
    init(_ label: String, _ color: SwiftUI.Color, help: String, _ action: Action, run: @escaping () -> Void) {
        self.label = label; self.color = color; self.help = help; self.action = action; self.run = run
    }
    var body: some View {
        Chip(text: label, color: color, hover: hover)
            .padding(.leading, 4)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: run)
            .help("\(help) (\(Keymap.shared.bindings[action]?.display ?? "—"))")
    }
}

/// CLI, model and effort chip; click drops a TUI list (`▸ opus`) below it instead of a native menu.
private struct ModelPicker: View {
    @ObservedObject var tabs: Tabs
    @ObservedObject private var catalog = AgentCatalog.shared
    @State private var hover: String?
    private var open: Bool { tabs.showModels }


    var body: some View {
        let cli = tabs.current?.agent ?? ClaudeCLI()
        let list = catalog.models[cli.id] ?? []
        let current = tabs.current?.model
        let effort = tabs.current?.effort
        let picked = list.first { $0.id == current }
        let label = picked?.label ?? current.map(modelLabel) ?? L("varsayılan", "default")
        let levels = picked?.efforts ?? (cli.id == "claude" ? ClaudeCLI.efforts : [])
        Chip(text: "\(label)\(effort.map { "·\($0)" } ?? "") \(open ? "▴" : "▾")", color: Ansi.blue, hover: open)
            .lineLimit(1)
            .padding(.leading, 4)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tabs.modelFrames["chip"] = $0 }
            .onTapGesture { tabs.showModels.toggle() }
            .help(L("CLI, model ve effort (bu sekme)", "CLI, model and effort (this tab)"))
            .overlay(alignment: .topTrailing) {
                if open {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if catalog.installed.count > 1 {
                                title("cli")
                                ForEach(catalog.installed, id: \.id) { c in
                                    row("cli:" + c.id, label: c.id, picked: c.id == cli.id, closes: false) {
                                        // A running CLI keeps its tab; the pick is for the next start.
                                        if tabs.current?.runningAgent == nil { tabs.current?.pick(c) } else { NSSound.beep() }
                                    }
                                }
                                title("model")
                            }
                            if cli.id != "claude" {
                                row("default", label: L("varsayılan", "default"), picked: current == nil) { tabs.current?.switchModel(nil) }
                            }
                            ForEach(list) { m in
                                row(m.id, label: m.label, picked: m.id == current) { tabs.current?.switchModel(m.id) }
                            }
                            if !levels.isEmpty {
                                title("effort")
                                ForEach(levels, id: \.self) { e in
                                    row("effort:" + e, label: e, picked: e == effort) { tabs.current?.switchEffort(e) }
                                }
                            }
                            if cli.id != "claude", tabs.current?.agentActive == true {
                                Text(L("sonraki açılışta geçerli", "applies on the next start")).foregroundStyle(Ansi.dim)
                                    .padding(.horizontal, 8).padding(.top, 6)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: cli.id == "claude" ? 150 : 270)
                    .frame(maxHeight: 520)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Ansi.bg)
                    .overlay(Rectangle().stroke(Ansi.blue.opacity(0.6), lineWidth: 1))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tabs.modelFrames["list"] = $0 }
                    .offset(y: 28)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.1), value: open)
    }

    private func title(_ text: String) -> some View {
        Text(text).foregroundStyle(Ansi.dim).padding(.horizontal, 8).padding(.top, 6)
    }

    private func row(_ m: String, label: String, picked: Bool, closes: Bool = true, pick: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Text(picked ? "▸ " : "  ").foregroundStyle(Ansi.blue)
            Text(label).foregroundStyle(picked ? Ansi.blue : hover == m ? Ansi.white : Ansi.text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(hover == m ? Ansi.blue.opacity(0.18) : .clear)
        .contentShape(Rectangle())
        .onHover { hover = $0 ? m : nil }
        .onTapGesture {
            pick()
            tabs.objectWillChange.send()
            if closes { tabs.showModels = false }
        }
    }
}

/// Pill-shaped button face: tinted fill and outline in the button's color, brighter on hover.
private struct Chip: View {
    let text: String, color: SwiftUI.Color, hover: Bool
    var body: some View {
        Text(text)
            .foregroundStyle(hover ? Ansi.white : color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(color.opacity(hover ? 0.28 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(color.opacity(hover ? 0.9 : 0.45), lineWidth: 1))
    }
}

/// Current tab's folder, home shortened to ~ (like the prompt). Truncates from the left when tight.
private struct FolderLabel: View {
    @ObservedObject var session: Session
    var body: some View {
        if let path = session.folder {
            Text(StreamMode.hide((path as NSString).abbreviatingWithTildeInPath))
                .foregroundStyle(Ansi.dim)
                .lineLimit(1)
                .truncationMode(.head)
                .help(StreamMode.hide(path))
        }
    }
}

/// One run of tabs; a project group gets a label, a tinted background and a colored top line.
private struct RunView: View {
    let run: TabBar.Run
    @ObservedObject var tabs: Tabs

    var body: some View {
        let color = Ansi.project(run.project)
        HStack(spacing: 0) {
            if run.grouped, let project = run.project {
                // Group label: ▌easymac-landing 3
                Text("▌").foregroundStyle(color).padding(.leading, 2)
                Text(StreamMode.hide(project.lastPathComponent, as: L("proje", "project"))).foregroundStyle(color).bold()
                Text(" \(run.items.count) ").foregroundStyle(Ansi.dim)
            }
            ForEach(run.items, id: \.session.id) { item in
                TabItem(
                    session: item.session,
                    index: item.index,
                    selected: item.session.id == tabs.selected,
                    shown: tabs.visible.contains(item.session.id),
                    color: color,
                    grouped: run.grouped,
                    select: { tabs.select(item.session.id) },
                    close: { afterUIEvent { tabs.close(item.session) } }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(run.grouped ? color.opacity(0.10) : SwiftUI.Color.clear)
        .overlay(alignment: .top) {
            Rectangle().fill(run.grouped ? color : SwiftUI.Color.clear).frame(height: 2)
        }
    }
}

/// ` 1 title ✕ ` — tab number takes the project color; the selected tab is filled and underlined.
struct TabItem: View {
    @ObservedObject var session: Session
    let index: Int
    let selected: Bool
    let shown: Bool // on screen: selected, or beside it in a split
    let color: SwiftUI.Color
    let grouped: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hover = false

    var body: some View {
        let accent = grouped ? color : Ansi.cyan
        HStack(spacing: 0) {
            Text(" \(index + 1) ")
                .foregroundStyle(selected ? Ansi.onAccent : grouped ? color : Ansi.dim)
                .background(selected ? accent : .clear)
            if session.state != .none {
                Text(" " + session.state.glyph).foregroundStyle(session.state.color).bold()
                    .help(session.state.label).accessibilityLabel(session.state.label)
            }
            Text(" " + session.shownTitle)
                .foregroundStyle(selected ? Ansi.white : Ansi.dim)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: grouped ? 150 : 200, alignment: .leading)
            Group {
                if session.attention && !selected {
                    Text(" ●").foregroundStyle(Ansi.yellow) // Claude finished / waiting here
                } else {
                    Text(" ✕").foregroundStyle(hover ? Ansi.red : Ansi.dim).onTapGesture(perform: close)
                        .opacity(hover || selected ? 1 : 0)
                }
            }
            Text(" ")
        }
        .frame(height: 31)
        .background(hover && !selected ? Ansi.line.opacity(0.5) : .clear)
        .overlay(alignment: .bottom) {
            Rectangle().fill(selected ? accent : shown ? accent.opacity(0.4) : .clear).frame(height: 2)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

struct TerminalHost: NSViewRepresentable {
    let term: LocalProcessTerminalView
    func makeNSView(context: Context) -> LocalProcessTerminalView { term }
    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
}
