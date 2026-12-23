import Foundation

/// What users add without building okiTerm: panel boxes (`~/.okiterm/boxes`) and color schemes
/// (`~/.okiterm/themes`). The format is described in `guide`, which is written to ~/.okiterm/EXTENDING.md
/// for people and their coding CLIs to read. Keep the two in step.

/// A terminal color scheme: background, text, and the 16 ANSI colors (normal 0-7, then bright 8-15).
struct Scheme: Equatable {
    let name: String, bg: UInt32, fg: UInt32, palette: [UInt32]
    /// Light background: okiTerm's own UI switches to dark text (see Ansi).
    var light: Bool { (bg >> 16 & 0xFF) + (bg >> 8 & 0xFF) + (bg & 0xFF) > 384 }

    init(name: String, bg: UInt32, fg: UInt32, palette: [UInt32]) {
        self.name = name; self.bg = bg; self.fg = fg; self.palette = palette
    }

    /// A theme file; nil when something is missing or not a color.
    init?(json data: Data) {
        struct File: Decodable { let name, background, foreground: String, palette: [String] }
        func color(_ s: String) -> UInt32? {
            let hex = s.hasPrefix("#") ? s.dropFirst() : s[...]
            return hex.count == 6 && hex.allSatisfy(\.isHexDigit) ? UInt32(hex, radix: 16) : nil
        }
        guard let f = try? JSONDecoder().decode(File.self, from: data), !f.name.isEmpty,
              let bg = color(f.background), let fg = color(f.foreground) else { return nil }
        let palette = f.palette.compactMap(color)
        guard palette.count == 16, f.palette.count == 16 else { return nil }
        self.init(name: f.name, bg: bg, fg: fg, palette: palette)
    }
}

/// A script whose output is a box in the side panel.
struct PanelBox: Equatable, Identifiable {
    let id: String // file name
    let path: String, title: String, every: Double, date: Date

    /// The executable files of `folder`. `# title: x` and `# every: 30` (seconds) are read from their first lines.
    static func load(_ folder: URL) -> [PanelBox] {
        files(folder).filter { FileManager.default.isExecutableFile(atPath: $0.path) }.map { url in
            let handle = try? FileHandle(forReadingFrom: url)
            let head = String(decoding: (try? handle?.read(upToCount: 2000)) ?? Data(), as: UTF8.self)
            var info: [String: String] = [:]
            for line in head.split(separator: "\n").prefix(15) {
                let text = line.drop { "#/ ".contains($0) } // `#` or `//` comments
                guard text.count < line.count, let colon = text.firstIndex(of: ":") else { continue }
                info[String(text[..<colon])] = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            let every = info["every"].flatMap(Double.init).flatMap { $0.isFinite ? min(max($0, 2), 86400) : nil }
            return PanelBox(id: url.lastPathComponent, path: url.path,
                            title: info["title"].flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent,
                            every: every ?? 30, date: modified(url.path))
        }
    }

    /// Runs the script in the project folder. stderr is shown too, so a broken script says why.
    func run(project: String?, path: String?) -> [String] {
        let out = runTool("/bin/sh", ["-c", "\"$0\" 2>&1 | head -c 20000", self.path], path: path, cwd: project, timeout: 10)
        return out.split(separator: "\n", omittingEmptySubsequences: false).prefix(41).map(String.init).dropLast(out.hasSuffix("\n") ? 1 : 0).prefix(40).map { String($0.prefix(400)) }
    }
}

/// Plain files of a folder, by name.
private func files(_ folder: URL) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)) ?? [])
        .filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
}

/// Splits a line at its color codes. `color` is a palette index, nil = normal text. Other codes are dropped.
func colorRuns(_ line: String) -> [(text: String, color: Int?)] {
    var runs: [(text: String, color: Int?)] = [], color: Int?
    let parts = line.components(separatedBy: "\u{1B}[")
    for (i, part) in parts.enumerated() {
        var text = part[...]
        if i > 0 {
            guard let end = part.unicodeScalars.firstIndex(where: { (0x40...0x7E).contains($0.value) }) else { continue }
            if part[end] == "m" {
                for code in part[..<end].split(separator: ";", omittingEmptySubsequences: false).map({ Int($0) ?? 0 }) {
                    if code == 38 || code == 48 { break } // 256 colors and RGB: not supported
                    switch code {
                    case 0, 39: color = nil
                    case 30...37: color = code - 30
                    case 90...97: color = code - 82
                    default: break
                    }
                }
            }
            text = part[part.index(after: end)...]
        }
        let clean = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }))
        if !clean.isEmpty { runs.append((clean, color)) }
    }
    return runs
}

enum Extensions {
    static let boxes = ClaudeBridge.dir.appendingPathComponent("boxes")
    static let themes = ClaudeBridge.dir.appendingPathComponent("themes")
    static let guideFile = ClaudeBridge.dir.appendingPathComponent("EXTENDING.md")

    /// Creates the folders and writes the guide of this version. On every launch.
    static func install() {
        for dir in [boxes, themes] { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try? guide.write(to: guideFile, atomically: true, encoding: .utf8)
    }

    /// Valid color schemes, and the names of the files that are not.
    static func loadThemes() -> (schemes: [Scheme], broken: [String]) {
        var schemes: [Scheme] = [], broken: [String] = []
        for url in files(themes) where url.pathExtension == "json" {
            if let s = (try? Data(contentsOf: url)).flatMap(Scheme.init(json:)), !schemes.contains(where: { $0.name == s.name }) {
                schemes.append(s)
            } else { broken.append(url.lastPathComponent) }
        }
        return (schemes, broken)
    }

    static let guide = """
    # Extending okiTerm

    Add these files and okiTerm picks them up right away: no build, no restart. Updates keep them.
    okiTerm rewrites this file on every launch; edits to it are lost.

    ## Panel boxes: `~/.okiterm/boxes/<name>`

    An executable file (`chmod +x`) in any language. What it prints is shown as a box in the side panel.

    ```sh
    #!/bin/sh
    # title: disk
    # every: 60
    df -h / | awk 'NR == 2 { printf "free \\033[32m%s\\033[0m\\n", $4 }'
    ```

    - `# title:` is the box title (default: the file name). `# every:` is how often it runs, in seconds
      (default 30, at least 2). Both go in the first 15 lines, as `#` or `//` comments.
    - It runs in the project folder of the current tab, with the user's own PATH, while the panel is open.
    - A line fits about 35 characters. At most 40 lines are shown.
    - Colors: ANSI codes 30-37 and 90-97; `\\033[0m` resets. They follow the theme. Other codes are ignored.
    - Error output is shown too. A run is stopped after 10 seconds. Print nothing to hide the box.
    - No input: a box only shows text.
    - The user turns a new box on once, in the panel under "extensions". Never do that for them.
    - Boxes run with all of the user's permissions. Read a script from someone else before turning it on.

    ## Color schemes: `~/.okiterm/themes/<name>.json`

    ```json
    {
      "name": "My Theme",
      "background": "#101418",
      "foreground": "#E6E6E6",
      "palette": ["#1C1C1C", "#E06C75", "#98C379", "#E5C07B", "#61AFEF", "#C678DD", "#56B6C2", "#ABB2BF",
                  "#5C6370", "#E06C75", "#98C379", "#E5C07B", "#61AFEF", "#C678DD", "#56B6C2", "#FFFFFF"]
    }
    ```

    `palette` is exactly 16 colors: black, red, green, yellow, blue, magenta, cyan, white, then the bright
    ones. okiTerm's own UI uses the bright ones, so keep them readable on the background. Pick the scheme in
    settings (⌘,) under theme. A name that okiTerm already has replaces the built-in scheme.

    ## Everything else

    New features need the source: https://github.com/oktaytopraksoy-dev/okiTerm (see AGENTS.md there).
    """
}
