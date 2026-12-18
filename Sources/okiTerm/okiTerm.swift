import AppKit
import Darwin
import SwiftTerm
import SwiftUI
import UserNotifications

// Model aliases understood by `claude --model` and `/model`.
let models = ["fable", "opus", "sonnet", "haiku"]

@main
struct OkiTermApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Single window; tabs live inside it (our own tab bar, not macOS window tabs).
        Window("okiTerm", id: "main") {
            ContentView(tabs: .shared)
                .frame(minWidth: 700, minHeight: 400)
        }
        .commands {
            // Same actions as the shortcuts, for discovery and mouse use. No key equivalents here:
            // keys are handled (and rebound) by AppDelegate's monitor, a menu copy would go stale.
            CommandMenu("Eylemler") {
                ForEach(["sekmeler", "panel", "claude", "görünüm"], id: \.self) { group in
                    Section(group) {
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
        Settings { KeyboardSettings() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        ClaudeBridge.install()
        UNUserNotificationCenter.current().delegate = self
        ClaudeBridge.requestNotifications()

        // Needed when launched as a bare binary (swift run) instead of a .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSWindow.allowsAutomaticWindowTabbing = false

        // App shortcuts. A local monitor sees keys before the terminal and the menus do,
        // and SwiftTerm's keyDown is not overridable.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { Self.handle(event) ? nil : event }
        }
    }

    /// ⌘Q with claude running in any tab asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let n = Tabs.shared.sessions.filter(\.claudeRunning).count
            return n == 0 || Tabs.shared.confirm("\(n) sekmede claude çalışıyor. Çıkılsın mı?") ? .terminateNow : .terminateCancel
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

    @MainActor
    private static func handle(_ event: NSEvent) -> Bool {
        let tabs = Tabs.shared
        let keymap = Keymap.shared
        let panel = PanelModel.shared

        // Settings window is waiting for a new shortcut: this key press is it.
        if keymap.recording != nil { keymap.record(event); return true }

        // Shortcuts only act in the terminal window (⌘W in Settings must close Settings).
        guard let window = event.window, window === tabs.current?.term.window else { return false }
        let term = window.firstResponder as? LocalProcessTerminalView
        if panel.focused && term != nil { panel.focused = false } // a click moved focus back

        if let action = keymap.action(for: event), perform(action, term: term) { return true }
        if panel.focused && panel.key(event) { return true }

        // ⌘1…⌘9: jump to tab (fixed, keycodes of the number row).
        let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        if event.modifierFlags.intersection(Shortcut.relevant) == .command, let n = digits[event.keyCode] {
            tabs.select(index: n - 1)
            return true
        }
        return false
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
        case .focusPanel: panel.focus()
        case .focusTerminal: if panel.focused { panel.unfocus() }
        case .togglePanel, .toggleEye:
            let key = action == .togglePanel ? "showPanel" : "showEye" // same keys as the @AppStorage
            let d = UserDefaults.standard
            d.set(!(d.object(forKey: key) as? Bool ?? true), forKey: key)
        case .startClaude: tabs.current?.startClaude()
        case .openFolder: tabs.current?.openFolder()
        case .fontBigger: Theme.zoom(1, terms: tabs.sessions.map(\.term))
        case .fontSmaller: Theme.zoom(-1, terms: tabs.sessions.map(\.term))
        case .fontReset: Theme.zoom(nil, terms: tabs.sessions.map(\.term))
        case .find:
            // SwiftTerm's own find bar (next/prev, case, regex) opens from a Find menu item's tag.
            let item = NSMenuItem()
            item.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
            tabs.current?.term.performFindPanelAction(item)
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
    @Published private(set) var account: ClaudeStatus? // newest status from any tab (usage limits)

    var current: Session? { sessions.first { $0.id == selected } }

    private init() {
        // Reopen last run's tabs in their folders (folders that are gone are skipped).
        let d = UserDefaults.standard
        for dir in d.stringArray(forKey: "tabDirs") ?? [] where FileManager.default.fileExists(atPath: dir) {
            add(directory: dir)
        }
        if sessions.isEmpty { add() } else { select(index: d.integer(forKey: "tabSelected")) }
        // ponytail: 1s polling of ~/.okiterm/state; switch to file watching if it ever costs anything.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let tabs = Tabs.shared
                tabs.account = ClaudeStatus.load(ClaudeBridge.lastStatusURL)
                let before = tabs.sessions.map(\.project)
                for s in tabs.sessions { s.poll(focused: NSApp.isActive && s.id == tabs.selected) }
                if tabs.sessions.map(\.project) != before { tabs.objectWillChange.send() } // regroup tab bar
            }
        }
    }

    /// New tab opens right after the current one, in the same folder (so project tabs stay together).
    func add(directory: String? = nil) {
        let session = Session(directory: directory ?? current?.directory) { [weak self] in self?.remove($0) }
        let index = sessions.firstIndex { $0.id == selected }.map { $0 + 1 } ?? sessions.count
        withAnimation(.snappy(duration: 0.2)) { sessions.insert(session, at: index) }
        select(session.id)
    }

    /// Called on quit; shells are still alive, so each tab's folder is known.
    func save() {
        let d = UserDefaults.standard
        d.set(sessions.compactMap(\.directory), forKey: "tabDirs")
        d.set(sessions.firstIndex { $0.id == selected } ?? 0, forKey: "tabSelected")
    }

    func closeCurrent() {
        if let current { close(current) }
    }

    func close(_ session: Session) {
        if session.claudeRunning && !confirm("Bu sekmede claude çalışıyor. Kapatılsın mı?") { return }
        remove(session) // first, so the terminate callback finds nothing to remove
        session.term.terminate()
    }

    /// Called on close and when the shell exits by itself (`exit`).
    private func remove(_ session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        withAnimation(.snappy(duration: 0.2)) { _ = sessions.remove(at: index) }
        try? FileManager.default.removeItem(at: ClaudeBridge.statusURL(session.id))
        if sessions.isEmpty { return NSApp.terminate(nil) }
        if selected == session.id { select(sessions[min(index, sessions.count - 1)].id) }
    }

    /// Asks before killing a running claude session. True = go ahead.
    func confirm(_ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "Claude oturumu sonlanır, yarım kalan iş kaybolur."
        alert.addButton(withTitle: "Kapat")
        alert.addButton(withTitle: "Vazgeç")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func select(_ id: Session.ID) {
        selected = id
        // Next runloop: the view is unhidden by then and can take focus.
        DispatchQueue.main.async { [weak self] in
            guard let term = self?.current?.term else { return }
            term.window?.makeFirstResponder(term)
            // Black title bar to match the terminal. ponytail: set here since select() always runs
            // once the window exists; idempotent.
            term.window?.backgroundColor = .black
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
    let term = LocalProcessTerminalView(frame: .zero)
    @Published var title = "zsh"
    @Published private(set) var status: ClaudeStatus?
    @Published private(set) var claudeActive = false // refreshed by poll(), drives the UI
    @Published private(set) var project: URL?          // project folder of the tab's current dir
    @Published private(set) var attention = false    // Claude finished or is waiting for you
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
        env["OKITERM_USER_ZDOTDIR"] = env["ZDOTDIR"] ?? NSHomeDirectory()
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
            currentDirectory: directory ?? NSHomeDirectory()
        )
    }

    func send(_ text: String) { term.send(txt: text) }

    /// Asks the PTY which process is in the foreground, so we always know if claude is
    /// really running (it may have exited with /exit or Ctrl+C).
    var claudeRunning: Bool {
        guard let pgid = foregroundPid else { return false }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pgid, &buf, UInt32(buf.count)) > 0 else { return false }
        // Native install runs as ~/.local/share/claude/versions/<ver>.
        return String(cString: buf).contains("claude")
    }

    /// Process group in the terminal's foreground: the shell, or whatever it is running.
    private var foregroundPid: pid_t? {
        guard let fd = term.process?.childfd, fd >= 0 else { return nil }
        let pgid = tcgetpgrp(fd)
        return pgid > 0 ? pgid : nil
    }

    /// Current folder of whatever runs in the foreground (shell or claude).
    var directory: String? { foregroundPid.flatMap(cwd(of:)) }

    /// This tab's model; new tabs start with the last one picked anywhere.
    var model = UserDefaults.standard.string(forKey: "model") ?? "opus"

    func startClaude() {
        if claudeRunning { return NSSound.beep() }
        send("claude --model \(model)\r") // the zsh `claude` wrapper adds okiTerm's --settings
    }

    /// Inside a running claude session `/model x` switches in place.
    func switchModel(_ model: String) {
        self.model = model
        UserDefaults.standard.set(model, forKey: "model")
        if claudeRunning { send("/model \(model)\r") }
    }

    /// Runs a slash command in claude. Ctrl+U first clears a half-typed line so it isn't glued on.
    func runSlash(_ command: String) {
        guard claudeRunning else { return NSSound.beep() }
        send("\u{15}\(command)\r")
    }

    /// Called every second: refresh panel data and pick up hook events.
    func poll(focused: Bool) {
        let running = claudeRunning
        if running != claudeActive { claudeActive = running }
        // Kept after claude exits, so the summary still shows the last session's numbers.
        status = ClaudeStatus.load(ClaudeBridge.statusURL(id))

        let dir = (running ? status?.projectDir : nil) ?? foregroundPid.flatMap(cwd(of:))
        let root = dir.map(projectRoot)
        if root != project { project = root }

        if focused, attention { attention = false }
        guard let event = ClaudeEvent.take(ClaudeBridge.eventURL(id)), !focused else { return }
        attention = true
        let waiting = event.hookEventName == "Notification"
        ClaudeBridge.notify(
            tab: id,
            title: waiting ? "Claude seni bekliyor" : "Claude bitirdi",
            body: "\(title)" + (waiting ? " — \(event.message ?? "")" : "")
        )
    }

    func openFolder() {
        // cd only makes sense at the shell prompt; inside claude it would be sent as a prompt.
        if claudeRunning { return NSSound.beep() }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let dir = "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        send("cd \(dir)\r")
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
    @AppStorage("hideEyeInClaude") private var hideEyeInClaude = true

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TabBar(tabs: tabs)
                // greg's live eye on its own strip, in place of the ~/.zshrc banner (skipped in okiTerm).
                if eyeVisible {
                    HStack {
                        GregView(colorIndex: eyeColor).fixedSize()
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.black)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                ZStack {
                    // All terminals stay mounted so their shells keep running; only the selected one shows.
                    ForEach(tabs.sessions) { session in
                        let active = session.id == tabs.selected
                        TerminalHost(term: session.term)
                            .opacity(active ? 1 : 0)
                            .allowsHitTesting(active)
                    }
                }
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
        .fontDesign(.monospaced) // panel and tabs use the terminal's font family
        .background(Color.black)
        .preferredColorScheme(.dark)
        .navigationTitle(tabs.current?.title ?? "okiTerm")
        .toolbar {
            ToolbarItemGroup {
                Button("Klasör", systemImage: "folder") { tabs.current?.openFolder() }
                // Shows and sets the current tab's model (each tab keeps its own).
                Picker("Model", selection: Binding(
                    get: { tabs.current?.model ?? "opus" },
                    set: { new in tabs.current?.switchModel(new); tabs.objectWillChange.send() }
                )) {
                    ForEach(models, id: \.self) { Text($0.capitalized).tag($0) }
                }
                Button("Claude", systemImage: "sparkles") { tabs.current?.startClaude() }
                    .help("Claude'u başlat (\(Keymap.shared.bindings[.startClaude]?.display ?? "—"))")
                Button("Panel", systemImage: "sidebar.right") { showPanel.toggle() }
                    .help("Sağ panel (\(Keymap.shared.bindings[.togglePanel]?.display ?? "—"))")
                SettingsLink { Label("Kısayollar", systemImage: "keyboard") }
                    .help("Kısayol ayarları (⌘,)")
            }
        }
    }
}

extension ContentView {
    /// Eye shows unless turned off, or (with the setting on) claude is running in this tab.
    var eyeVisible: Bool {
        showEye && !(hideEyeInClaude && tabs.current?.claudeActive == true)
    }
}

struct TabBar: View {
    @ObservedObject var tabs: Tabs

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
            Text(" [+] ")
                .foregroundStyle(Ansi.green)
                .onTapGesture { tabs.add() }
                .help("Yeni sekme (⌘T) · aynı klasörde açılır")
        }
        .font(Ansi.font)
        .frame(height: 32)
        .background(Color.black)
        .overlay(alignment: .bottom) { Rectangle().fill(Ansi.line).frame(height: 1) }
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
                Text(project.lastPathComponent).foregroundStyle(color).bold()
                Text(" \(run.items.count) ").foregroundStyle(Ansi.dim)
            }
            ForEach(run.items, id: \.session.id) { item in
                TabItem(
                    session: item.session,
                    index: item.index,
                    selected: item.session.id == tabs.selected,
                    color: color,
                    grouped: run.grouped,
                    select: { tabs.select(item.session.id) },
                    close: { tabs.close(item.session) }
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
    let color: SwiftUI.Color
    let grouped: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hover = false

    var body: some View {
        let accent = grouped ? color : Ansi.cyan
        HStack(spacing: 0) {
            Text(" \(index + 1) ")
                .foregroundStyle(selected ? Color.black : grouped ? color : Ansi.dim)
                .background(selected ? accent : .clear)
            Text(" " + session.title)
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
            Rectangle().fill(selected ? accent : .clear).frame(height: 2)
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
