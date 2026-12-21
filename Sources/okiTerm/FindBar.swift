import SwiftTerm
import SwiftUI

/// ⌘F search over the terminal, drawn like the side panel's boxes instead of SwiftTerm's native bar.
/// ⏎ next, ⇧⏎ previous, esc closes.
struct FindBar: View {
    let term: TerminalView
    @State private var query = ""
    @AppStorage(Lang.key) private var language = ""
    @State private var options = SearchOptions()
    @State private var summary: (index: Int, total: Int) = (0, 0)
    @FocusState private var focused: Bool
    @State private var saved: (NSColor, NSColor)? // selection colors to put back on close

    var body: some View {
        Box(L("ara", "find"), color: Ansi.yellow) {
            HStack(spacing: 0) {
                Text("/ ").foregroundStyle(Ansi.yellow)
                TextField("", text: $query, prompt: Text(L("ara…", "find…")).foregroundStyle(Ansi.dim))
                    .textFieldStyle(.plain)
                    .foregroundStyle(Ansi.white)
                    .focused($focused)
                    .frame(width: 220)
                    .onSubmit { find(forward: true) }
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        find(forward: false)
                        return .handled
                    }
                    .onExitCommand(perform: close)
                Text(query.isEmpty ? "" : summary.total == 0 ? L("yok", "none") : "\(summary.index)/\(summary.total)")
                    .foregroundStyle(summary.total == 0 && !query.isEmpty ? Ansi.red : Ansi.dim)
                    .frame(minWidth: 60, alignment: .trailing)
            }
            HStack(spacing: 12) {
                Key("↑") { find(forward: false) }
                Key("↓") { find(forward: true) }
                Toggle("Aa", $options.caseSensitive)
                Toggle(".*", $options.regex)
                Toggle(L("kelime", "word"), $options.wholeWord)
                Spacer()
                Key("✕", color: Ansi.red, action: close)
            }
        }
        .font(Ansi.font)
        .frame(width: 400)
        .background(Ansi.bg)
        .onAppear {
            focused = true
            // All matches yellow, the current one (the selection) solid orange: Theme's faint blue selection is too weak here.
            term.highlightsAllSearchMatches = true
            saved = (term.selectedTextBackgroundColor, term.selectedTextForegroundColor)
            term.selectedTextBackgroundColor = NSColor(hex: 0xFF8A00)
            term.selectedTextForegroundColor = .black
        }
        .onDisappear { // esc, ✕ and ⌘F all close through here
            term.highlightsAllSearchMatches = false
            if let saved { (term.selectedTextBackgroundColor, term.selectedTextForegroundColor) = saved }
        }
        .onChange(of: query) { find(forward: true) }
        .onChange(of: options) { find(forward: true) }
        // The highlights repaint with every frame, the counter only on a find: output that arrives
        // later (claude redrawing, a command printing) left it at "none" over painted matches.
        // ponytail: polls; SwiftTerm keeps the count until the content changes, so a quiet screen costs nothing.
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            guard !query.isEmpty else { return }
            summary = term.searchMatchSummary(query, options: options)
        }
    }

    private func find(forward: Bool) {
        guard !query.isEmpty else { term.clearSearch(); summary = (0, 0); return }
        _ = forward ? term.findNext(query, options: options) : term.findPrevious(query, options: options)
        summary = term.searchMatchSummary(query, options: options)
    }

    private func close() {
        term.clearSearch()
        Tabs.shared.showFind = false
        term.window?.makeFirstResponder(term)
    }

    private func Key(_ label: String, color: SwiftUI.Color = Ansi.cyan, action: @escaping () -> Void) -> some View {
        Text("[\(label)]").foregroundStyle(color).contentShape(Rectangle()).onTapGesture(perform: action)
    }

    private func Toggle(_ label: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 0) {
            Text(on.wrappedValue ? "[✓]" : "[ ]").foregroundStyle(on.wrappedValue ? Ansi.green : Ansi.dim)
            Text(label).foregroundStyle(Ansi.white)
        }
        .contentShape(Rectangle())
        .onTapGesture { on.wrappedValue.toggle() }
    }
}
