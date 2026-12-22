import SwiftUI

// Panel boxes for Monitor.swift's data, and the diff modal.

extension ClaudeState {
    /// Different shapes, not only colors.
    var glyph: String {
        switch self {
        case .none: " "
        case .working: "▸"
        case .yourTurn: "✓"
        case .needsYou: "!"
        }
    }
    var color: Color {
        switch self {
        case .none: Ansi.dim
        case .working: Ansi.blue
        case .yourTurn: Ansi.green
        case .needsYou: Ansi.red
        }
    }
}

/// Every tab running a coding CLI: state, context, cost; click goes there. Hidden while the current tab is the only one.
struct SessionsBox: View {
    @ObservedObject var tabs: Tabs

    var body: some View {
        let running = Array(tabs.sessions.enumerated()).filter { $0.element.agentActive }
        if running.contains(where: { $0.element.id != tabs.selected }) {
            Box(L("oturumlar", "sessions"), color: Ansi.blue) {
                ForEach(running, id: \.element.id) { i, s in
                    NavRow(id: "tab:\(s.id)") { SessionRow(session: s, number: i + 1, current: s.id == tabs.selected) }
                }
            }
        }
    }
}

private struct SessionRow: View {
    @ObservedObject var session: Session
    let number: Int, current: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("\(session.state.glyph) ").foregroundStyle(session.state.color).bold()
                Text("\(number) ").foregroundStyle(Ansi.project(session.project))
                Text(session.shownTitle).foregroundStyle(current ? Ansi.white : Ansi.text).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 0) {
                Text("  " + (session.claudeActive ? "" : "\(session.active?.id ?? "") · ") + session.state.label).foregroundStyle(session.state.color)
                Spacer(minLength: 4)
                Text(session.status?.contextPercent.map { "ctx \(Int($0.rounded()))%" } ?? "").foregroundStyle(Ansi.dim)
                Text(session.status?.cost.map { String(format: " $%.2f", $0) } ?? "").foregroundStyle(Ansi.yellow)
            }
        }
    }
}

/// Subagents the current session is running: what for, which tool, how long.
struct AgentsBox: View {
    @ObservedObject var session: Session

    var body: some View {
        let agents = session.agents
        if !agents.running.isEmpty || agents.finished > 0 {
            Box(L("alt ajanlar", "subagents"), color: Ansi.cyan) {
                ForEach(agents.running) { a in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            Text("▸ ").foregroundStyle(Ansi.blue)
                            Text(a.type).foregroundStyle(Ansi.white).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(a.started, style: .timer).foregroundStyle(Ansi.dim)
                        }
                        Text("  " + [StreamMode.hide(a.task), a.tool].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(Ansi.dim).lineLimit(1)
                    }
                    .help(StreamMode.hide(a.task))
                }
                if agents.finished > 0 { Comment(L("\(agents.finished) bitti", "\(agents.finished) finished")) }
            }
        }
    }
}

/// Branch and changed files; click shows the file's diff.
struct GitBox: View {
    static let limit = 12
    @ObservedObject private var model = PanelModel.shared

    var body: some View {
        if let git = model.git {
            Box("git", color: Ansi.red) {
                Text(StreamMode.hide(git.branch)).foregroundStyle(Ansi.cyan).lineLimit(1).truncationMode(.middle)
                if git.files.isEmpty { Comment(L("değişiklik yok", "no changes")) }
                if StreamMode.on {
                    if !git.files.isEmpty { Comment(L("\(git.files.count) dosya değişti", "\(git.files.count) files changed")) }
                } else {
                    ForEach(git.files.prefix(Self.limit)) { file in
                        NavRow(id: "git:\(file.path)") {
                            HStack(spacing: 0) {
                                Text(file.code.replacingOccurrences(of: " ", with: "·") + " ").foregroundStyle(color(file.code))
                                Text(file.path).foregroundStyle(Ansi.white).lineLimit(1).truncationMode(.head)
                            }
                        }
                        .help(file.path)
                    }
                    if git.files.count > Self.limit {
                        Comment(L("+\(git.files.count - Self.limit) dosya", "+\(git.files.count - Self.limit) files"))
                    }
                }
            }
        }
    }

    private func color(_ code: String) -> Color {
        code == "??" || code.contains("A") ? Ansi.green : code.contains("D") || code.contains("U") ? Ansi.red : Ansi.yellow
    }
}

/// The diff modal: old and new line numbers, a -/+ column, changed lines tinted.
struct DiffView: View {
    let diff: Diff
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Text(diff.title).foregroundStyle(Ansi.cyan).bold().lineLimit(1).truncationMode(.head)
                if diff.added + diff.removed > 0 {
                    Text("  +\(diff.added)").foregroundStyle(Ansi.green).bold()
                    Text(" -\(diff.removed)").foregroundStyle(Ansi.red).bold()
                }
                Spacer(minLength: 8)
                Text("[ esc ✕ ]").foregroundStyle(Ansi.dim).onTapGesture(perform: close)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(diff.rows.indices, id: \.self) { i in row(diff.rows[i]) }
                    if diff.cut > 0 { Comment(L("+\(diff.cut) satır daha", "+\(diff.cut) more lines")) }
                }
                .textSelection(.enabled)
            }
        }
        .font(.system(size: 13, design: .monospaced))
        .padding(16)
        .frame(maxWidth: 1000, maxHeight: .infinity)
        .background(Ansi.bg)
        .overlay(Rectangle().stroke(Ansi.line, lineWidth: 1))
    }

    @ViewBuilder
    private func row(_ r: Diff.Row) -> some View {
        switch r.kind {
        case .note:
            Text(r.text.isEmpty ? " " : r.text).foregroundStyle(Ansi.text).frame(maxWidth: .infinity, alignment: .leading)
        case .hunk:
            Text("⋯ " + r.text).foregroundStyle(Ansi.cyan).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Ansi.cyan.opacity(0.08))
                .padding(.vertical, 4)
        case .same, .added, .removed:
            let color = r.kind == .added ? Ansi.green : r.kind == .removed ? Ansi.red : Ansi.text
            HStack(alignment: .top, spacing: 0) {
                number(r.old)
                number(r.new)
                Text(r.kind == .added ? "+" : r.kind == .removed ? "-" : " ").bold().frame(width: 24)
                Text(r.text.isEmpty ? " " : r.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(color)
            .background(r.kind == .same ? Color.clear : color.opacity(0.14))
        }
    }

    private func number(_ n: Int?) -> some View {
        Text(n.map(String.init) ?? "").foregroundStyle(Ansi.dim).lineLimit(1).frame(width: 44, alignment: .trailing)
    }
}
