import GregKit
import AppKit
import Carbon
import SwiftUI

/// Everything a shortcut can do. Raw values are the keys in ~/.okiterm/keybindings.json.
enum Action: String, CaseIterable, Codable {
    case newTab, closeTab, nextTab, prevTab, splitRight, splitDown, joinTabs
    case focusPanel, focusTerminal, togglePanel, toggleEye, toggleTodo
    case startClaude, openFolder
    case fontBigger, fontSmaller, fontReset
    case find, clearScreen, toggleStream
    case newline, deleteLine, lineStart, lineEnd
    case settings

    static let groups = ["sekmeler", "panel", "claude", "görünüm", "düzenleme"] // ids; groupTitle shows them
    static func groupTitle(_ g: String) -> String {
        Lang.en ? (["sekmeler": "tabs", "görünüm": "view", "düzenleme": "editing"][g] ?? g) : g
    }
    /// Settings rows, in on-screen order (arrow keys walk this list).
    static let ordered = groups.flatMap { g in allCases.filter { $0.group == g } }

    var title: String {
        switch self {
        case .newTab: L("Yeni sekme", "New tab")
        case .closeTab: L("Sekmeyi kapat", "Close tab")
        case .nextTab: L("Sonraki sekme", "Next tab")
        case .prevTab: L("Önceki sekme", "Previous tab")
        case .splitRight: L("Yana böl", "Split right")
        case .splitDown: L("Alta böl", "Split down")
        case .joinTabs: L("Projenin sekmelerini tek ekranda birleştir/ayır", "Show the project's tabs together / apart")
        case .toggleStream: L("Yayın modu (mail ve proje adlarını gizle)", "Stream mode (hide emails and project names)")
        case .focusPanel: L("Panele geç", "Focus panel")
        case .focusTerminal: L("Terminale dön", "Back to terminal")
        case .togglePanel: L("Paneli aç/kapat", "Show/hide panel")
        case .toggleEye: L("Gözü (greg) aç/kapat", "Show/hide the eye (greg)")
        case .toggleTodo: L("Todo çekmecesi (aç/geç)", "Todo drawer (open/focus)")
        case .settings: L("Ayarlar (aç/kapat)", "Settings (open/close)")
        case .startClaude: L("CLI'ı başlat (claude, codex…)", "Start the CLI (claude, codex…)")
        case .openFolder: L("Klasör aç", "Open folder")
        case .fontBigger: L("Yazıyı büyüt", "Bigger text")
        case .fontSmaller: L("Yazıyı küçült", "Smaller text")
        case .fontReset: L("Yazı boyutunu sıfırla", "Reset text size")
        case .find: L("Terminalde ara", "Find in terminal")
        case .clearScreen: L("Ekranı temizle", "Clear screen")
        case .newline: L("Yeni satır (Claude)", "New line (Claude)")
        case .deleteLine: L("Satırı sil", "Delete line")
        case .lineStart: L("Satır başı", "Line start")
        case .lineEnd: L("Satır sonu", "Line end")
        }
    }

    var group: String {
        switch self {
        case .newTab, .closeTab, .nextTab, .prevTab, .splitRight, .splitDown, .joinTabs: "sekmeler"
        case .focusPanel, .focusTerminal, .togglePanel, .toggleEye, .toggleTodo: "panel"
        case .startClaude, .openFolder: "claude"
        case .fontBigger, .fontSmaller, .fontReset, .find, .clearScreen, .toggleStream, .settings: "görünüm"
        case .newline, .deleteLine, .lineStart, .lineEnd: "düzenleme"
        }
    }

    /// Holding the key repeats the action; everything else runs once per press.
    var repeats: Bool {
        switch self {
        case .nextTab, .prevTab, .fontBigger, .fontSmaller: true
        default: terminalBytes != nil
        }
    }

    /// Editing actions type control bytes into the terminal; they only apply while it has focus.
    var terminalBytes: [UInt8]? {
        switch self {
        case .newline: [0x1B, 0x0D] // ESC CR = newline in Claude Code
        case .deleteLine: [0x15]    // Ctrl+U
        case .lineStart: [0x01]     // Ctrl+A
        case .lineEnd: [0x05]       // Ctrl+E
        default: nil
        }
    }
}

/// A key + modifiers. Matched by keyCode (physical key), so it works on any keyboard layout.
struct Shortcut: Codable, Hashable {
    var keyCode: UInt16
    var mods: UInt
    var char: String // for display only

    static let relevant: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    init(_ keyCode: UInt16, _ mods: NSEvent.ModifierFlags, _ char: String) {
        self.keyCode = keyCode
        self.mods = mods.intersection(Self.relevant).rawValue
        self.char = char
    }

    init(event: NSEvent) {
        self.init(event.keyCode, event.modifierFlags, event.charactersIgnoringModifiers ?? "")
    }

    func matches(_ event: NSEvent) -> Bool {
        event.keyCode == keyCode && event.modifierFlags.intersection(Self.relevant).rawValue == mods
    }

    var display: String {
        let m = NSEvent.ModifierFlags(rawValue: mods)
        var s = ""
        if m.contains(.control) { s += "⌃" }
        if m.contains(.option) { s += "⌥" }
        if m.contains(.shift) { s += "⇧" }
        if m.contains(.command) { s += "⌘" }
        let names: [UInt16: String] = [36: "⏎", 48: "⇥", 49: "space", 51: "⌫", 53: "esc", 117: "⌦",
                                       123: "←", 124: "→", 125: "↓", 126: "↑",
                                       116: "PgUp", 121: "PgDn", 115: "Home", 119: "End", 114: "help",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
                                       98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        if let name = names[keyCode] { return s + name }
        let c = Self.layoutChar(keyCode) ?? char
        // AppKit gives function keys private-use characters (U+F700…), which no font draws.
        if c.isEmpty || c.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) }) { return s + "key \(keyCode)" }
        return s + c.uppercased()
    }

    /// What the key prints on the current keyboard layout (keys match by position, so a US-labeled
    /// default like "]" is "ü" on Turkish Q).
    static func layoutChar(_ keyCode: UInt16) -> String? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue()
        let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
        var dead: UInt32 = 0, len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                       OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        let s = String(utf16CodeUnits: chars, count: len)
        return s.isEmpty || s.unicodeScalars.allSatisfy { $0.value < 0x20 } ? nil : s
    }
}

@MainActor
final class Keymap: ObservableObject {
    static let shared = Keymap()
    static let url = ClaudeBridge.dir.appendingPathComponent("keybindings.json")

    static let defaults: [Action: Shortcut] = [
        .newTab: Shortcut(17, .command, "t"),
        .closeTab: Shortcut(13, .command, "w"),
        .nextTab: Shortcut(30, [.command, .shift], "]"),
        .prevTab: Shortcut(33, [.command, .shift], "["),
        .splitRight: Shortcut(2, .command, "d"),
        .splitDown: Shortcut(2, [.command, .shift], "d"),
        .joinTabs: Shortcut(5, [.command, .shift], "g"),
        .toggleStream: Shortcut(4, [.command, .shift], "h"),
        .focusPanel: Shortcut(30, .command, "]"),
        .focusTerminal: Shortcut(33, .command, "["),
        .togglePanel: Shortcut(35, [.command, .shift], "p"),
        .toggleEye: Shortcut(14, [.command, .shift], "e"),
        .toggleTodo: Shortcut(17, [.command, .shift], "t"),
        .settings: Shortcut(43, .command, ","),
        .startClaude: Shortcut(40, [.command, .shift], "k"),
        .openFolder: Shortcut(31, [.command, .shift], "o"),
        // Turkish Q: "-" shrinks, the "*" key next to it grows (US: "=" and "-").
        .fontBigger: Shortcut(27, .command, "*"),
        .fontSmaller: Shortcut(24, .command, "-"),
        .fontReset: Shortcut(29, .command, "0"),
        .find: Shortcut(3, .command, "f"),
        .clearScreen: Shortcut(40, .command, "k"),
        .newline: Shortcut(36, .shift, "\r"),
        .deleteLine: Shortcut(51, .command, ""),
        .lineStart: Shortcut(123, .command, ""),
        .lineEnd: Shortcut(124, .command, ""),
    ]

    @Published private(set) var bindings: [Action: Shortcut]
    @Published var recording: Action?
    @Published var cursor: Action? = Action.ordered.first // settings row under the arrow keys
    @Published private(set) var note: String?

    private init() {
        // Missing or unknown entries fall back to defaults; a broken file never blocks the app.
        var b = Self.defaults
        if let data = try? Data(contentsOf: Self.url),
           let saved = try? JSONDecoder().decode([String: Shortcut?].self, from: data) {
            for (key, value) in saved {
                guard let action = Action(rawValue: key) else { continue }
                b[action] = value // null = deliberately unbound
            }
        }
        bindings = b
    }

    func action(for event: NSEvent) -> Action? {
        bindings.first { $0.value.matches(event) }?.key
    }

    /// Next key press while recording: esc cancels, a lone ⌫ unbinds, anything else is assigned.
    func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let mods = event.modifierFlags.intersection(Shortcut.relevant)
        defer { recording = nil }
        switch (event.keyCode, mods.isEmpty) {
        case (53, true): note = nil
        case (51, true):
            bindings[action] = nil
            note = L("\(action.title): kısayol kaldırıldı", "\(action.title): shortcut removed")
            save()
        case (_, true):
            note = L("En az bir değiştirici tuş gerekli (⌘ ⌥ ⌃ ⇧)", "Needs at least one modifier key (⌘ ⌥ ⌃ ⇧)")
        default:
            let shortcut = Shortcut(event: event)
            if let taken = bindings.first(where: { $0.value == shortcut && $0.key != action })?.key {
                bindings[taken] = nil
                note = L("\(shortcut.display) \"\(taken.title)\" eyleminden alındı", "\(shortcut.display) taken from \"\(taken.title)\"")
            } else {
                note = nil
            }
            bindings[action] = shortcut
            save()
        }
    }

    /// Settings modal keys: ↑↓ pick a row, ⏎/space start recording it, ⌫ unbinds it.
    func key(_ event: NSEvent) {
        let list = Action.ordered
        let i = cursor.flatMap(list.firstIndex) ?? 0
        switch event.keyCode {
        case 126: cursor = list[max(i - 1, 0)]
        case 125: cursor = list[min(i + 1, list.count - 1)]
        case 36, 49: recording = list[i]
        case 51, 117:
            bindings[list[i]] = nil
            note = L("\(list[i].title): kısayol kaldırıldı", "\(list[i].title): shortcut removed")
            save()
        default: break
        }
    }

    func reset() {
        bindings = Self.defaults
        note = L("Varsayılanlara dönüldü", "Back to defaults")
        save()
    }

    private func save() {
        let out = Dictionary(uniqueKeysWithValues: Action.allCases.map { ($0.rawValue, bindings[$0]) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(out).write(to: Self.url)
    }
}

// MARK: - Settings modal (⌘,), drawn over the main window

struct KeyboardSettings: View {
    @ObservedObject private var keymap = Keymap.shared
    @AppStorage("theme") private var theme = "" // redraw on theme change (Ansi colors are computed)
    @AppStorage(Lang.key) private var language = "" // and on language change
    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 0) {
                    Text(L("ayarlar", "settings")).foregroundStyle(Ansi.cyan).bold()
                    Spacer()
                    Text("[ esc ✕ ]").foregroundStyle(Ansi.dim)
                        .onTapGesture { Tabs.shared.showSettings = false }
                }
                Text(L("# ↑↓ seç · ⏎ değiştir · ⌫ kaldır · esc kapat", "# ↑↓ select · ⏎ change · ⌫ remove · esc close")).foregroundStyle(Ansi.dim)
                ForEach(Action.groups, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Action.groupTitle(group)).foregroundStyle(Ansi.yellow)
                        ForEach(Action.allCases.filter { $0.group == group }, id: \.self) { action in
                            BindingRow(action: action)
                        }
                    }
                }
                EyeColorRow()
                HStack(spacing: 0) {
                    Text("⌘1…⌘9").foregroundStyle(Ansi.cyan)
                    Text(L("  sekmeye git (sabit)", "  go to tab (fixed)")).foregroundStyle(Ansi.dim)
                }
                if let note = keymap.note { Text(note).foregroundStyle(Ansi.yellow) }
                HStack(spacing: 16) {
                    Text(L("[ varsayılana dön ]", "[ reset to defaults ]")).foregroundStyle(Ansi.red).onTapGesture { keymap.reset() }
                    Text(L("[ json'u aç ]", "[ open json ]")).foregroundStyle(Ansi.cyan).onTapGesture {
                        NSWorkspace.shared.open(Keymap.url)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: keymap.cursor) { _, a in
            if let a { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(a) } }
        }
        }
        .font(Ansi.font)
        .foregroundStyle(Ansi.text)
        .background(Ansi.bg)
        .frame(width: 480).frame(maxHeight: 600)
        .overlay(Rectangle().stroke(Ansi.line, lineWidth: 1))
        .shadow(color: .black, radius: 20)
        .preferredColorScheme(Theme.current.light ? .light : .dark)
        .onDisappear { keymap.recording = nil }
    }
}

/// Göz rengi: click cycles through greg's presets.
private struct EyeColorRow: View {
    @AppStorage("theme") private var theme = ""
    @AppStorage(Lang.key) private var language = ""
    @AppStorage("eyeColor") private var eyeColor = 1
    @AppStorage("eyeStyle") private var eyeStyle = ""
    @AppStorage("hideEyeInClaude") private var hideEyeInClaude = true
    @AppStorage(SmoothCaret.key) private var smoothCursor = true
    @AppStorage(SmoothCaret.trailKey) private var cursorTrail = true

    /// Next/previous eye; the natural one ("") comes before the first style.
    private func stepStyle(_ by: Int) {
        let ids = [""] + EyeStyle.all.map(\.id)
        eyeStyle = ids[((ids.firstIndex(of: eyeStyle) ?? 0) + by + ids.count) % ids.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("dil", "language")).foregroundStyle(Ansi.yellow)
            HStack(spacing: 0) {
                Text(L("arayüz dili", "interface language")).foregroundStyle(Ansi.white)
                Spacer()
                Text(Lang.en ? "[ English ▸ ]" : "[ Türkçe ▸ ]").foregroundStyle(Ansi.cyan)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { language = Lang.en ? "tr" : "en" }
            Text(L("tema", "theme")).foregroundStyle(Ansi.yellow).padding(.top, 10)
            HStack(spacing: 0) {
                Text(L("renk şeması", "color scheme")).foregroundStyle(Ansi.white)
                Spacer()
                Text("[ \(Theme.current.name) ▸ ]").foregroundStyle(Ansi.cyan)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture {
                let names = Theme.schemes.map(\.name)
                let next = names[((names.firstIndex(of: Theme.current.name) ?? 0) + 1) % names.count]
                Theme.select(next, terms: Tabs.shared.sessions.map(\.term))
            }
            Text(L("göz", "eye")).foregroundStyle(Ansi.yellow).padding(.top, 10)
            HStack(spacing: 0) {
                Text(L("stil", "style")).foregroundStyle(Ansi.white)
                Spacer()
                Text("[ ◂ ").foregroundStyle(Ansi.cyan).contentShape(Rectangle()).onTapGesture { stepStyle(-1) }
                Text(EyeStyle.named(eyeStyle)?.name ?? L("doğal", "natural")).foregroundStyle(Ansi.cyan)
                    .contentShape(Rectangle()).onTapGesture { stepStyle(1) }
                Text(" ▸ ]").foregroundStyle(Ansi.cyan).contentShape(Rectangle()).onTapGesture { stepStyle(1) }
            }
            .padding(.horizontal, 4)
            // Live preview: looks at the mouse, click to blink (sharingan types also spin).
            GregView(colorIndex: eyeColor, style: eyeStyle, cols: 100, rows: 40, fontSize: 5).fixedSize().background(Color.black)
                .frame(maxWidth: .infinity)
            if EyeStyle.named(eyeStyle) == nil {
                HStack(spacing: 0) {
                    Text(L("renk", "color")).foregroundStyle(Ansi.white)
                    Spacer()
                    Text("[ \(Greg.colors[eyeColor.clamped(0, Greg.colors.count - 1)].name) ▸ ]").foregroundStyle(Ansi.cyan)
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
                .onTapGesture { eyeColor = (eyeColor + 1) % Greg.colors.count }
            }
            HStack(spacing: 0) {
                Text(L("CLI açılınca gözü kapat", "hide the eye while a CLI runs")).foregroundStyle(Ansi.white)
                Spacer()
                Text(hideEyeInClaude ? "[✓]" : "[ ]").foregroundStyle(hideEyeInClaude ? Ansi.green : Ansi.dim)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { hideEyeInClaude.toggle() }
            BuddyRow()
            Text(L("imleç", "cursor")).foregroundStyle(Ansi.yellow).padding(.top, 10)
            HStack(spacing: 0) {
                Text(L("kayarak geçsin", "smooth movement")).foregroundStyle(Ansi.white)
                Spacer()
                Text(smoothCursor ? "[✓]" : "[ ]").foregroundStyle(smoothCursor ? Ansi.green : Ansi.dim)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { smoothCursor.toggle() }
            HStack(spacing: 0) {
                Text(L("arkasında iz bıraksın", "leave a trail")).foregroundStyle(Ansi.white)
                Spacer()
                Text(cursorTrail ? "[✓]" : "[ ]").foregroundStyle(cursorTrail ? Ansi.green : Ansi.dim)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { cursorTrail.toggle() }
        }
    }
}

/// Karakter: who sits above claude's input box.
private struct BuddyRow: View {
    @AppStorage(BuddyCharacter.key) private var buddy = ""

    private func step(_ by: Int) {
        let ids = [""] + BuddyCharacter.all.map(\.id)
        buddy = ids[((ids.firstIndex(of: buddy) ?? 0) + by + ids.count) % ids.count]
        for s in Tabs.shared.sessions { (s.term as? DropTerminal)?.placeBuddy() }
    }

    var body: some View {
        let character = BuddyCharacter.all.first { $0.id == buddy }
        Text(L("claude karakteri", "claude character")).foregroundStyle(Ansi.yellow).padding(.top, 10)
        if BuddyCharacter.all.isEmpty {
            Text(L("~/.okiterm/characters boş", "~/.okiterm/characters is empty")).foregroundStyle(Ansi.dim).padding(.horizontal, 4)
        } else {
            HStack(spacing: 0) {
                Text(L("karakter", "character")).foregroundStyle(Ansi.white)
                Spacer()
                Text("[ ◂ ").foregroundStyle(Ansi.cyan).contentShape(Rectangle()).onTapGesture { step(-1) }
                Text(character?.info.name ?? L("yok", "none")).foregroundStyle(Ansi.cyan)
                    .contentShape(Rectangle()).onTapGesture { step(1) }
                Text(" ▸ ]").foregroundStyle(Ansi.cyan).contentShape(Rectangle()).onTapGesture { step(1) }
            }
            .padding(.horizontal, 4)
            if let character {
                BuddyPreview(id: character.id)
                    .frame(width: character.info.width, height: character.info.height)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct BindingRow: View {
    let action: Action
    @AppStorage("theme") private var theme = ""
    @AppStorage(Lang.key) private var language = ""
    @ObservedObject private var keymap = Keymap.shared
    @State private var hover = false

    var body: some View {
        let recording = keymap.recording == action
        let selected = keymap.cursor == action
        HStack(spacing: 0) {
            Text(selected ? "›" : " ").foregroundStyle(Ansi.cyan).frame(width: 12, alignment: .leading)
            Text(action.title).foregroundStyle(Ansi.white)
            Spacer()
            if recording {
                Text(L("[ tuşa bas… ]", "[ press keys… ]")).foregroundStyle(Ansi.onAccent).background(Ansi.cyan)
            } else if let s = keymap.bindings[action] {
                Text("[ \(s.display) ]").foregroundStyle(Ansi.cyan)
            } else {
                Text("[ — ]").foregroundStyle(Ansi.dim)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(selected || recording ? Ansi.cyan.opacity(0.22) : hover ? Ansi.line.opacity(0.6) : .clear)
        .contentShape(Rectangle())
        .id(action)
        .onHover { hover = $0 }
        .onTapGesture { keymap.cursor = action; keymap.recording = recording ? nil : action }
    }
}
