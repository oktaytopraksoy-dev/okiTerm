import AppKit
import SwiftTerm

/// Sliding caret: glides to its new cell instead of jumping; long jumps also leave a fading trail.
/// SwiftTerm still draws and positions the caret; this only animates its layer.
@MainActor
final class SmoothCaret {
    static let key = "smoothCursor" // UserDefaults, toggled in settings; on by default
    static let trailKey = "cursorTrail" // kitty-style trail behind the caret; on by default
    private weak var caret: NSView?
    private var last: CGPoint?
    private var token: NSObjectProtocol?

    /// SwiftTerm's caret view is internal: find it among the terminal's subviews. Called often,
    /// it hooks a newly created caret (e.g. after a font change) and is a no-op otherwise.
    func attach(to term: NSView) {
        guard let view = Self.find(in: term), view !== caret else { return }
        if let token { NotificationCenter.default.removeObserver(token) }
        caret = view
        last = nil
        view.postsFrameChangedNotifications = true
        token = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: view, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
    }

    // ponytail: matches SwiftTerm's class name; if an update renames it the caret just stops sliding.
    private static func find(in view: NSView) -> NSView? {
        for sub in view.subviews {
            if String(describing: type(of: sub)) == "CaretView" { return sub }
            if let found = find(in: sub) { return found }
        }
        return nil
    }

    private func moved() {
        guard let layer = caret?.layer else { return }
        let to = layer.position // NSView layers anchor at (0,0): position is the cell's corner
        defer { last = to }
        guard let previous = last, previous != to else { return }
        let distance = hypot(to.x - previous.x, to.y - previous.y)
        // Like kitty's cursor_trail_start_threshold: one-cell steps (typing) leave no trail, jumps do.
        if Self.on(Self.trailKey), distance > layer.bounds.width * 2 {
            trail(layer, from: previous, to: to)
        }
        guard Self.on(Self.key), distance < 600 else { return } // big jumps (clear, redraw): no glide
        // The caret glides to its new cell; mid-glide (key repeat) it starts from where it is now.
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = layer.presentation()?.position ?? previous
        anim.toValue = to
        anim.duration = 0.12
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(anim, forKey: "slide")
    }

    private static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A quad stretched from the old caret cell to the new one that collapses into the new cell,
    /// corners facing the motion arriving first and the trailing ones last (like kitty's cursor_trail).
    /// `lead`: share of the time the leading corners take; trailing ones take all of it.
    private func trail(_ caret: CALayer, from: CGPoint, to: CGPoint, duration: Double = 0.25, lead: Double = 0.3) {
        // Not caret.backgroundColor: SwiftTerm sets it to clear and draws the caret in draw(_:).
        guard let parent = caret.superlayer, let color = caretColor() else { return }
        let size = caret.bounds.size
        // Positions are corners (anchor 0,0); the quad's corners are offsets from the cell center.
        let move = CGPoint(x: to.x - from.x, y: to.y - from.y)
        let from = CGPoint(x: from.x + size.width / 2, y: from.y + size.height / 2)
        let corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
        let speed = corners.map { $0.x * move.x + $0.y * move.y > 0 ? lead : 1.0 }
        let steps = 12
        let paths: [CGPath] = (0...steps).map { i in
            let path = CGMutablePath()
            for (k, c) in corners.enumerated() {
                let t = min(1, Double(i) / Double(steps) / speed[k])
                let e = 1 - pow(1 - t, 3) // ease-out
                let p = CGPoint(x: from.x + move.x * e + c.x, y: from.y + move.y * e + c.y)
                k == 0 ? path.move(to: p) : path.addLine(to: p)
            }
            path.closeSubpath()
            return path
        }
        let shape = CAShapeLayer()
        shape.fillColor = color
        shape.opacity = 0.6
        shape.path = paths.last
        parent.insertSublayer(shape, below: caret)
        let anim = CAKeyframeAnimation(keyPath: "path")
        anim.values = paths
        anim.duration = duration
        CATransaction.begin()
        CATransaction.setCompletionBlock { shape.removeFromSuperlayer() }
        shape.add(anim, forKey: "trail")
        CATransaction.commit()
    }

    private func caretColor() -> CGColor? {
        var view = caret?.superview
        while let v = view, !(v is TerminalView) { view = v.superview }
        return (view as? TerminalView)?.caretColor.cgColor
    }
}
