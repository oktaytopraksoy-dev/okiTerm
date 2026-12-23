import SwiftUI

/// The user's boxes and color schemes (see Extensions), kept in step with their folders.
@MainActor
final class ExtensionModel: ObservableObject {
    static let shared = ExtensionModel()
    @Published private(set) var boxes: [PanelBox] = []
    @Published private(set) var broken: [String] = [] // theme files that can't be read
    @Published fileprivate var output: [String: [String]] = [:] // box id + project → lines
    /// Boxes the user turned on. A file appearing in the folder never runs by itself: a CLI may have put it there.
    @Published private(set) var enabled = Set(UserDefaults.standard.stringArray(forKey: "boxes") ?? [])
    private var watcher: FileWatcher?

    private init() {
        reload()
        watcher = FileWatcher([Extensions.boxes.path, Extensions.themes.path], latency: 0.5) { _ in
            MainActor.assumeIsolated { ExtensionModel.shared.reload() }
        }
    }

    private func reload() {
        boxes = PanelBox.load(Extensions.boxes)
        let themes = Extensions.loadThemes()
        broken = themes.broken
        guard themes.schemes != Theme.custom else { return }
        let before = Theme.current
        Theme.custom = themes.schemes
        // Later: on launch this runs while Tabs is still being set up.
        if Theme.current != before { DispatchQueue.main.async { Theme.repaint(Tabs.shared.sessions.map(\.term)) } }
    }

    func toggle(_ box: PanelBox) {
        if enabled.remove(box.id) == nil { enabled.insert(box.id) }
        UserDefaults.standard.set(enabled.sorted(), forKey: "boxes")
    }
}

/// The boxes that are on, then the list to turn them on and off.
struct ExtensionBoxes: View {
    @ObservedObject var session: Session
    @ObservedObject private var model = ExtensionModel.shared

    var body: some View {
        ForEach(model.boxes.filter { model.enabled.contains($0.id) }) { box in
            ScriptBox(box: box, project: session.project?.path)
        }
        Box(L("eklentiler", "extensions"), color: Ansi.blue) {
            ForEach(model.boxes) { box in
                NavRow(id: "box:\(box.id)") { Check(on: model.enabled.contains(box.id), label: box.title) }
                    .help(StreamMode.hide(box.path))
            }
            if model.boxes.contains(where: { !model.enabled.contains($0.id) }) {
                Comment(L("betik çalıştırır, bildiğini aç", "runs a script: turn on what you know"))
            }
            ForEach(model.broken, id: \.self) { Text(L("okunamadı: themes/\($0)", "can't read themes/\($0)")).foregroundStyle(Ansi.red) }
            NavRow(id: "box+") { Text(L("[ + yeni kutu yazdır ]", "[ + have a box written ]")).foregroundStyle(Ansi.cyan) }
                .help(L("Sekmedeki CLI'ya yeni kutu yazdırır (~/.okiterm/EXTENDING.md)", "Has this tab's CLI write a new box (~/.okiterm/EXTENDING.md)"))
        }
    }
}

/// One script's output. Runs only while it is on screen in an open panel.
private struct ScriptBox: View {
    let box: PanelBox
    let project: String?
    @ObservedObject private var model = ExtensionModel.shared
    @AppStorage(StreamMode.key) private var stream = false

    private var key: String { "\(box.id)\n\(project ?? "")" }

    var body: some View {
        let lines = model.output[key]
        Group {
            if lines?.isEmpty != true {
                Box(box.title, color: Ansi.blue) {
                    if stream {
                        Comment("•••") // the output can hold names and paths
                    } else if let lines {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { Self.text($1).lineLimit(1).truncationMode(.tail) }
                        }
                    } else { Comment("…") }
                }
            } else { Color.clear.frame(height: 0) } // keeps the task below running
        }
        .task(id: "\(key)\n\(box.date.timeIntervalSince1970)") {
            let (box, project, key) = (box, project, key)
            while !Task.isCancelled {
                let path = AgentCatalog.shared.shell.path
                let out = await withCheckedContinuation { done in
                    DispatchQueue.global(qos: .utility).async { done.resume(returning: box.run(project: project, path: path.isEmpty ? nil : path)) }
                }
                if Task.isCancelled { return }
                if model.output[key] != out { model.output[key] = out }
                try? await Task.sleep(for: .seconds(box.every))
            }
        }
    }

    private static func text(_ line: String) -> Text {
        colorRuns(line).reduce(Text(verbatim: line.isEmpty ? " " : "")) { $0 + Text(verbatim: $1.text).foregroundColor($1.color.map(color)) }
    }

    /// Like the rest of the panel: colors in their bright version, "white" readable on a light theme.
    private static func color(_ i: Int) -> Color {
        switch i % 8 {
        case 0: Ansi.dim
        case 1: Ansi.red
        case 2: Ansi.green
        case 3: Ansi.yellow
        case 4: Ansi.blue
        case 5: Ansi.magenta
        case 6: Ansi.cyan
        default: Ansi.white
        }
    }
}
