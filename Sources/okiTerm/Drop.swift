import AppKit
import SwiftTerm

/// Terminal that accepts dropped files and images: their paths are pasted at the prompt,
/// which is also how claude attaches an image.
final class DropTerminal: LocalProcessTerminalView {
    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL] + Self.imageTypes
            + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// At launch select() runs before there is a window, and AppKit then gives the keys to whichever
    /// terminal it finds, possibly a hidden tab's: hand them to the current one once it is on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, Tabs.shared.current?.term === self,
                  window.firstResponder is DropTerminal || window.firstResponder === window else { return }
            window.makeFirstResponder(self)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        // All tabs are stacked and AppKit ignores SwiftUI's opacity, so a hidden tab may
        // receive the drop: always paste into the visible pane under the mouse.
        let tabs = Tabs.shared
        let under = tabs.sessions.first { s in
            tabs.visible.contains(s.id) && s.term.bounds.contains(s.term.convert(sender.draggingLocation, from: nil))
        }
        guard let session = under ?? tabs.current, let term = session.term as? DropTerminal else { return false }
        tabs.focus(term)
        let board = sender.draggingPasteboard
        // ponytail: drops/ is never emptied; prune old files at launch if it ever grows large.
        let drops = ClaudeBridge.dir.appendingPathComponent("drops")
        try? FileManager.default.createDirectory(at: drops, withIntermediateDirectories: true)

        let urls = board.readObjects(forClasses: [NSURL.self],
                                     options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            term.pastePaths(urls.map { Self.keep($0, in: drops) })
        } else if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
                  !promises.isEmpty {
            // e.g. the floating screenshot thumbnail: the file doesn't exist until we ask for it.
            for promise in promises {
                promise.receivePromisedFiles(atDestination: drops, operationQueue: .main) { url, error in
                    MainActor.assumeIsolated {
                        if error == nil { term.pastePaths([url]) } else { NSSound.beep() }
                    }
                }
            }
        } else if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            // Bare image data (dragged from a browser or preview): needs a file to have a path.
            let url = drops.appendingPathComponent("\(UUID().uuidString).png")
            guard (try? png.write(to: url)) != nil else { return false }
            term.pastePaths([url])
        } else {
            return false
        }
        term.window?.makeFirstResponder(term)
        return true
    }

    /// Files in a temporary folder (screenshot previews) vanish soon after the drag: copy them.
    private static func keep(_ url: URL, in folder: URL) -> URL {
        guard url.path.contains("/TemporaryItems/") else { return url }
        let copy = folder.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(url.lastPathComponent)")
        return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? url : copy
    }

    private func pastePaths(_ urls: [URL]) {
        var text = urls.map { shellEscape($0.path) }.joined(separator: " ") + " "
        if terminalStateSnapshot().bracketedPasteMode { text = "\u{1B}[200~\(text)\u{1B}[201~" }
        send(txt: text)
        rememberImages(urls)
    }

    // MARK: Clickable [Image #N]

    /// Images dropped into this tab since its claude session started, in order. Only for numbers
    /// claude hasn't sent yet: once a message is sent, the transcript has the real `[Image #N]`.
    // ponytail: an unsent ⌃V paste shifts this list's numbering until the message is sent.
    private var images: [URL] = []
    private var imagesSession: String?
    private var hookQueued = false
    private let smoothCaret = SmoothCaret()

    private func rememberImages(_ urls: [URL]) {
        _ = currentTranscript()
        images += urls.filter { NSImage(contentsOf: $0) != nil }
    }

    /// This tab's claude transcript; a new session empties the drop list (claude restarts at #1).
    private func currentTranscript() -> String? {
        let transcript = Tabs.shared.sessions.first { $0.term === self }?.status?.transcriptPath
        if transcript != imagesSession, imagesSession != nil { images = [] }
        imagesSession = transcript
        return transcript
    }

    /// The image claude calls `[Image #n]` in this tab's session.
    private func image(number n: Int) -> NSImage? {
        let transcript = currentTranscript()
        if let transcript, let data = TranscriptImages.of(transcript)[n] { return NSImage(data: data) }
        return images.indices.contains(n - 1) ? NSImage(contentsOf: images[n - 1]) : nil
    }

    /// A plain click on `[Image #N]` (or its thumbnail) opens that image in a modal; anything else is the terminal's.
    override func mouseDown(with event: NSEvent) {
        inputSelected = 0
        Tabs.shared.focus(self) // a click in another split pane makes it the current tab
        // Faded means text is under it: then the click is the text's.
        if !buddy.isHidden, buddy.alphaValue == 1, buddy.frame.contains(convert(event.locationInWindow, from: nil)) {
            buddyClick = true // claude must not see the release of a click it never got
            window?.makeFirstResponder(self)
            return buddy.ignite()
        }
        guard event.clickCount == 1, event.modifierFlags.intersection([.shift, .option, .command]).isEmpty,
              let image = image(at: convert(event.locationInWindow, from: nil))
        else { return super.mouseDown(with: event) }
        guard let window, let content = window.contentView else { return }
        let modal = ImageModal(image: image, frame: content.bounds)
        content.addSubview(modal)
        window.makeFirstResponder(modal)
    }

    /// Rows ⌘A selected in the input, 0 when the selection isn't ⌘A's.
    var inputSelected = 0

    private var buddyClick = false
    override func mouseUp(with event: NSEvent) {
        if buddyClick { buddyClick = false } else { super.mouseUp(with: event) }
    }
    override func mouseDragged(with event: NSEvent) {
        if !buddyClick { super.mouseDragged(with: event) }
    }

    // MARK: Thumbnails over `[Image #N]`

    private var thumbs: [NSView] = []

    private var cellSize: CGSize {
        // SwiftTerm snaps cells to whole pixels; unsnapped, the error adds up along the row.
        let scale = window?.backingScaleFactor ?? 1
        return CGSize(width: (("W" as NSString).size(withAttributes: [.font: font]).width * scale).rounded() / scale, height: caretFrame.height)
    }

    /// Covers each visible `[Image #N]` with a small square of the image and its number.
    // ponytail: rebuilt on every output burst; fine for a handful of images, reuse views if it ever shows in profiles.
    private func layoutThumbs() {
        thumbs.forEach { $0.removeFromSuperview() }
        thumbs = []
        let cell = cellSize
        guard cell.width > 0, cell.height > 0 else { return }
        for (r, row) in terminalStateSnapshot().visibleRows.enumerated() {
            let text = row.text
            // The regex is slow and this runs on every burst of output: skip the rows that can't match.
            guard text.utf8.contains(UInt8(ascii: "[")) else { continue }
            let widths = row.cellWidths.filter { $0 > 0 }
            for match in text.matches(of: #/\[Image #(\d+)\]/#) {
                guard let n = Int(match.output.1), let image = image(number: n) else { continue }
                let lo = text.distance(from: text.startIndex, to: match.range.lowerBound)
                let hi = text.distance(from: text.startIndex, to: match.range.upperBound)
                let col = widths.prefix(lo).reduce(0, +), span = widths[lo..<min(hi, widths.count)].reduce(0, +)
                let frame = CGRect(x: CGFloat(col) * cell.width, y: bounds.height - CGFloat(r + 1) * cell.height,
                                   width: CGFloat(span) * cell.width, height: cell.height)
                let thumb = Self.thumb(image, number: n, frame: frame, font: font)
                addSubview(thumb)
                thumbs.append(thumb)
            }
        }
    }

    // MARK: Character above claude's input box

    private let buddy = BuddyView(frame: .zero)

    /// Puts the character picked in settings in the right corner above the input box, faded while text runs under it.
    func placeBuddy() {
        let cell = cellSize
        let active = Tabs.shared.sessions.first { $0.term === self }?.claudeActive == true
        guard active, let character = BuddyCharacter.chosen, cell.width > 0, cell.height > 0 else { buddy.isHidden = true; return }
        let state = terminalStateSnapshot()
        let cols = state.dimensions.cols
        let rows = state.visibleRows.map { row in
            var cells: [Character] = []
            for (c, w) in zip(row.text, row.cellWidths.lazy.filter { $0 > 0 }) {
                cells.append(c == "\0" ? " " : c)
                if w == 2 { cells.append(" ") }
            }
            return Array(cells.prefix(cols)) + Array(repeating: " ", count: max(cols - cells.count, 0))
        }
        guard let top = inputBoxTop(in: rows) else { buddy.isHidden = true; return }
        let info = character.info
        // Its own size, less in a small pane.
        let scale = min(1, bounds.width * 0.35 / info.width, CGFloat(top) * cell.height * 0.7 / info.height)
        let size = CGSize(width: info.width * scale, height: info.height * scale)
        guard size.height >= 60 else { buddy.isHidden = true; return }
        let right = CGFloat(cols) * cell.width - 24 * scale // room for the flames
        buddy.frame = CGRect(x: right - size.width, y: bounds.height - CGFloat(top) * cell.height, width: size.width, height: size.height)
        let from = max(Int((right - size.width) / cell.width), 0), high = max(top - Int((size.height / cell.height).rounded(.up)), 0)
        let covers = rows[high..<top].contains { $0[min(from, $0.count)...].contains { $0 != " " } }
        let alpha: CGFloat = covers ? 0.25 : 1
        if buddy.alphaValue != alpha { buddy.alphaValue = alpha }
        buddy.show(character)
        buddy.isHidden = false
        if buddy.superview == nil { addSubview(buddy) }
    }

    private static func thumb(_ image: NSImage, number: Int, frame: CGRect, font: NSFont) -> NSView {
        let box = NSView(frame: frame)
        box.wantsLayer = true
        box.layer?.backgroundColor = Theme.background.cgColor
        let side = frame.height - 2
        let square = CALayer()
        square.frame = CGRect(x: 1, y: 1, width: side, height: side)
        square.contents = image
        square.contentsGravity = .resizeAspectFill
        square.masksToBounds = true
        square.cornerRadius = 3
        box.layer?.addSublayer(square)
        let label = NSTextField(labelWithString: "#\(number)")
        label.font = font
        label.textColor = NSColor(hex: Theme.palette[12])
        label.sizeToFit()
        label.frame.origin = CGPoint(x: side + 5, y: (frame.height - label.frame.height) / 2)
        box.addSubview(label)
        return box
    }

    private func image(at point: CGPoint) -> NSImage? {
        let cell = cellSize
        guard cell.width > 0, cell.height > 0 else { return nil }
        let rows = terminalStateSnapshot().visibleRows
        let r = Int((bounds.height - point.y) / cell.height), col = Int(point.x / cell.width)
        guard rows.indices.contains(r) else { return nil }
        // Column → character: wide characters take 2 cells (cellWidths has a 0 for the second).
        let widths = rows[r].cellWidths.filter { $0 > 0 }
        var index = 0, x = 0
        while index < widths.count, x + widths[index] <= col { x += widths[index]; index += 1 }
        return imageRef(in: rows[r].text, at: index).flatMap(image(number:))
    }

    private func hookCaret() {
        hookQueued = false
        smoothCaret.attach(to: self)
        layoutThumbs()
        placeBuddy()
    }

    /// Delegate callbacks can arrive while SwiftTerm holds the terminal lock: hook the caret
    /// on the next main-loop turn, once per burst of output.
    private func queueHookCaret() {
        guard !hookQueued else { return }
        hookQueued = true
        DispatchQueue.main.async { [weak self] in self?.hookCaret() }
    }

    override func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        super.rangeChanged(source: source, startY: startY, endY: endY)
        queueHookCaret()
    }

    override func scrolled(source: TerminalView, position: Double) {
        super.scrolled(source: source, position: position)
        queueHookCaret()
    }

    override func layout() {
        super.layout()
        queueHookCaret()
    }
}

/// Image over the window, dimmed behind; a click anywhere or esc closes it.
final class ImageModal: NSView {
    init(image: NSImage, frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        let view = NSImageView(image: image)
        view.imageScaling = .scaleProportionallyDown
        view.frame = bounds.insetBy(dx: bounds.width * 0.08, dy: bounds.height * 0.08)
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) { close() }
    override func cancelOperation(_ sender: Any?) { close() } // esc
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { close() } }

    private func close() {
        let window = window
        removeFromSuperview()
        window?.makeFirstResponder(Tabs.shared.current?.term)
    }
}
