import Foundation

/// One `- [ ] text` / `- [x] text` line of a project's TODO.md.
struct Todo: Equatable, Identifiable {
    let line: Int // index in the file, so edits keep every other line as it was
    let done: Bool
    let text: String
    var id: Int { line }
}

/// The project's TODO.md, edited in place (Claude reads and writes the same file, see CLAUDE.md).
enum TodoFile {
    static func url(_ project: URL) -> URL { project.appendingPathComponent("TODO.md") }

    static func load(_ project: URL) -> [Todo] {
        lines(project).enumerated().compactMap { parse($1, line: $0) }
    }

    static func parse(_ s: String, line: Int) -> Todo? {
        let t = s.drop { $0 == " " }
        for (mark, done) in [("- [ ] ", false), ("- [x] ", true), ("- [X] ", true)] where t.hasPrefix(mark) {
            return Todo(line: line, done: done, text: String(t.dropFirst(mark.count)))
        }
        return nil
    }

    static func toggle(_ todo: Todo, in project: URL) throws {
        try edit(todo, in: project) { lines in
            let box = lines[todo.line].range(of: "- [")!.upperBound // parse() checked it's there
            lines[todo.line].replaceSubrange(box...box, with: todo.done ? " " : "x")
        }
    }

    static func remove(_ todo: Todo, in project: URL) throws {
        try edit(todo, in: project) { $0.remove(at: todo.line) }
    }

    /// New item goes to the end of the `## Açık` section if there is one, else the end of the file.
    static func add(_ text: String, to project: URL) throws {
        var lines = lines(project)
        let item = "- [ ] " + text.trimmingCharacters(in: .whitespaces)
        if lines.isEmpty {
            lines = ["# TODO", "", item, ""]
        } else if let open = lines.firstIndex(where: { $0.hasPrefix("## Açık") }) {
            var end = lines[(open + 1)...].firstIndex { $0.hasPrefix("## ") } ?? lines.count
            while end > open + 1, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
            lines.insert(item, at: end)
        } else {
            if lines.last == "" { lines.removeLast() }
            lines += [item, ""]
        }
        try save(lines, project)
    }

    private static func lines(_ project: URL) -> [String] {
        (try? String(contentsOf: url(project), encoding: .utf8))?.components(separatedBy: "\n") ?? []
    }

    private static func save(_ lines: [String], _ project: URL) throws {
        try lines.joined(separator: "\n").write(to: url(project), atomically: true, encoding: .utf8)
    }

    /// Refuses when the line changed since the panel read it (e.g. Claude edited the file meanwhile).
    private static func edit(_ todo: Todo, in project: URL, _ change: (inout [String]) -> Void) throws {
        var lines = lines(project)
        guard todo.line < lines.count, parse(lines[todo.line], line: todo.line) == todo else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: L("TODO.md değişmiş, tekrar dene", "TODO.md changed, try again")])
        }
        change(&lines)
        try save(lines, project)
    }
}
