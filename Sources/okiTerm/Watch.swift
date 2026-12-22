import CoreServices
import Foundation

/// Tells when something under `paths` changes (FSEvents). Runs on the main thread, at most once per
/// `latency`, with the changed paths. Stops when released.
final class FileWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: ([String]) -> Void

    init(_ paths: [String], latency: TimeInterval, onChange: @escaping ([String]) -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque() // deinit stops the stream first
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        stream = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
            guard let info else { return }
            let changed = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue().onChange(changed)
        }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, FSEventStreamCreateFlags(flags))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

/// Folders to watch for a project: its repository (the git box lists all of it) or just itself,
/// plus the git folder when that is elsewhere (a worktree's `.git` is a file naming it).
func watchRoots(of project: URL) -> [String] {
    var dir = project
    while dir.path != "/" {
        let git = dir.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: git.path, isDirectory: &isDir) {
            guard !isDir.boolValue, let text = try? String(contentsOf: git, encoding: .utf8), text.hasPrefix("gitdir: ") else { return [dir.path] }
            let target = text.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
            return [dir.path, URL(fileURLWithPath: target, relativeTo: dir).standardizedFileURL.path]
        }
        dir.deleteLastPathComponent()
    }
    return [project.path]
}

/// Build output and git's own bookkeeping: busy, and nothing the panel shows.
func isNoise(_ path: String) -> Bool {
    path.hasSuffix(".lock") || ["/node_modules/", "/.build/", "/DerivedData/", "/.git/objects/", "/.git/logs/"].contains(where: path.contains)
        || path.hasPrefix(home.path + "/Library/")
}
