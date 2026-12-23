import AppKit
import SwiftUI

/// A character above claude's input box; its eyes follow the mouse.
/// Characters are folders in ~/.okiterm/characters (none ship with okiTerm): face.png, info.json, and
/// for each eye irisN.png (the part that moves) and maskN.png (the eye's opening, same size as the face).
struct BuddyCharacter {
    struct Info: Decodable {
        struct Eye: Decodable { var x, y, size: CGFloat } // iris square in face pixels, from the top left
        var name: String, order: Int?
        var width, height, moveX, moveY: CGFloat // move: how far the iris goes from its place, in pixels
        var aura: [String]? // flame colors as RRGGBB, outer then inner
        var eyes: [Eye]
    }
    let id: String, info: Info, folder: URL

    static let key = "buddy" // UserDefaults: the chosen id, "" = none
    static let folder = ClaudeBridge.dir.appendingPathComponent("characters")

    /// Read once per launch.
    @MainActor static let all: [BuddyCharacter] = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        .compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("info.json")),
                  let info = try? JSONDecoder().decode(Info.self, from: data), info.width > 0, info.height > 0 else { return nil }
            return BuddyCharacter(id: dir.lastPathComponent, info: info, folder: dir)
        }
        .sorted { ($0.info.order ?? .max, $0.id) < ($1.info.order ?? .max, $1.id) }

    @MainActor static var chosen: BuddyCharacter? {
        guard let id = UserDefaults.standard.string(forKey: key), !id.isEmpty else { return nil }
        return all.first { $0.id == id }
    }

    func image(_ name: String) -> CGImage? {
        NSImage(contentsOf: folder.appendingPathComponent(name + ".png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

final class BuddyView: NSView {
    private var shown: String?
    private var info: BuddyCharacter.Info?
    private let stage = CALayer() // face-pixel coordinates, scaled to the view
    private var irises: [CALayer] = []
    private var timer: Timer?
    private var look = CGPoint.zero
    private let flames = CAEmitterLayer() // behind the face, so only what rises past its outline shows
    private let fire = CALayer()
    private var burst = 0
    /// Takes clicks itself (settings); over a terminal they go through DropTerminal.
    var clickable = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false // flames rise past the picture
        flames.birthRate = 0
        fire.masksToBounds = true // nothing below the picture, where the input box is
        fire.addSublayer(flames)
        layer?.addSublayer(fire)
        stage.anchorPoint = .zero
        layer?.addSublayer(stage)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { clickable ? super.hitTest(point) : nil }
    override func mouseDown(with event: NSEvent) { ignite() }

    // MARK: Flames

    /// Two seconds of flames around the character; another click starts them over.
    func ignite() {
        guard let info else { return }
        let unit = bounds.height / 280 // sizes below are for a face 280pt high
        let colors = (info.aura ?? []).compactMap { UInt32($0, radix: 16) }.map { NSColor(hex: $0) }
        let outer = colors.first ?? NSColor(hex: 0xFF3A20), inner = colors.dropFirst().first ?? outer
        func cell(_ color: NSColor, _ image: CGImage?, rate: Float, life: Float, speed: CGFloat, scale: CGFloat, alpha: CGFloat) -> CAEmitterCell {
            let c = CAEmitterCell()
            c.contents = image
            c.color = color.withAlphaComponent(alpha).cgColor
            c.birthRate = rate
            c.lifetime = life
            c.lifetimeRange = life * 0.4
            c.velocity = speed * unit
            c.velocityRange = speed * 0.4 * unit
            c.emissionLongitude = .pi / 2
            c.emissionRange = .pi / 10
            c.yAcceleration = 60 * unit
            c.scale = scale * unit
            c.scaleRange = scale * 0.4 * unit
            c.scaleSpeed = -scale * 0.6 * unit / CGFloat(life)
            c.alphaSpeed = -Float(alpha) / life
            return c
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flames.emitterCells = [
            cell(outer, Self.tongue, rate: 150, life: 1, speed: 150, scale: 1.1, alpha: 0.5),
            cell(inner, Self.tongue, rate: 90, life: 0.8, speed: 120, scale: 0.6, alpha: 0.45),
            cell(inner, Self.spark, rate: 30, life: 1.4, speed: 210, scale: 0.35, alpha: 1),
        ]
        let w = bounds.width, h = bounds.height
        fire.frame = CGRect(x: -w * 0.5, y: 0, width: w * 2, height: h * 2)
        flames.frame = fire.bounds
        flames.emitterShape = .rectangle
        flames.emitterMode = .surface
        flames.emitterPosition = CGPoint(x: w, y: h * 0.42)
        flames.emitterSize = CGSize(width: w * 0.85, height: h * 0.75)
        flames.renderMode = Theme.current.light ? .unordered : .additive // added to white it would vanish
        flames.beginTime = CACurrentMediaTime() // else it opens as if it had burned all along
        flames.birthRate = 1
        CATransaction.commit()
        burst += 1
        let this = burst
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.burst == this { self?.flames.birthRate = 0 }
        }
    }

    /// A soft flame tongue: round below, pointed above.
    private static let tongue = drawn(72, 130) { ctx, w, h in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: w / 2, y: h))
        p.addCurve(to: CGPoint(x: w / 2, y: 0), control1: CGPoint(x: w * 0.6, y: h * 0.6), control2: CGPoint(x: w * 1.25, y: 0))
        p.addCurve(to: CGPoint(x: w / 2, y: h), control1: CGPoint(x: -w * 0.25, y: 0), control2: CGPoint(x: w * 0.4, y: h * 0.6))
        // Only the path's blurred shadow lands in the picture, so the flame has no edge.
        ctx.setShadow(offset: CGSize(width: 0, height: -2 * h), blur: 14, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.translateBy(x: w * 0.25, y: 2 * h + h * 0.12)
        ctx.scaleBy(x: 0.5, y: 0.76)
        ctx.addPath(p)
        ctx.fillPath()
    }
    private static let spark = drawn(24, 24) { ctx, w, h in glow(ctx, CGPoint(x: w / 2, y: h / 2), w / 2) }

    private static func glow(_ ctx: CGContext, _ center: CGPoint, _ radius: CGFloat) {
        let colors = [1, 0.75, 0].map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0) } as CFArray
        guard let g = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 0.4, 1]) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    private static func drawn(_ w: Int, _ h: Int, _ draw: (CGContext, CGFloat, CGFloat) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx, CGFloat(w), CGFloat(h))
        return ctx.makeImage()
    }

    func show(_ character: BuddyCharacter?) {
        guard character?.id != shown else { return }
        shown = character?.id
        info = character?.info
        stage.sublayers?.forEach { $0.removeFromSuperlayer() }
        irises = []
        guard let character else { return }
        let info = character.info
        let bounds = CGRect(x: 0, y: 0, width: info.width, height: info.height)
        stage.bounds = bounds
        func add(_ image: String, _ frame: CGRect, to parent: CALayer) -> CALayer {
            let l = CALayer()
            l.frame = frame
            l.contents = character.image(image)
            l.minificationFilter = .trilinear
            parent.addSublayer(l)
            return l
        }
        _ = add("face", bounds, to: stage)
        for (i, eye) in info.eyes.enumerated() {
            let socket = CALayer(), mask = CALayer()
            socket.frame = bounds
            mask.frame = bounds
            mask.contents = character.image("mask\(i)")
            socket.mask = mask
            stage.addSublayer(socket)
            irises.append(add("iris\(i)", CGRect(x: eye.x, y: info.height - eye.y - eye.size, width: eye.size, height: eye.size), to: socket))
        }
        needsLayout = true
        moveEyes()
    }

    override func layout() {
        super.layout()
        guard let info else { return }
        let scale = min(bounds.width / info.width, bounds.height / info.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        stage.position = CGPoint(x: (bounds.width - info.width * scale) / 2, y: 0)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard info != nil, !isHiddenOrHasHiddenAncestor, let window, window.occlusionState.contains(.visible) else { return }
        let mouse = NSEvent.mouseLocation
        let eyes = window.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil))
        // Full turn at 300pt away, so eyes in a corner of the window still use their whole range.
        let target = CGPoint(x: max(-1, min(1, (mouse.x - eyes.x) / 300)), y: max(-1, min(1, (mouse.y - eyes.y) / 300)))
        guard abs(target.x - look.x) > 0.005 || abs(target.y - look.y) > 0.005 else { return }
        look.x += (target.x - look.x) * 0.3
        look.y += (target.y - look.y) * 0.3
        moveEyes()
    }

    private func moveEyes() {
        guard let info else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for iris in irises {
            iris.setAffineTransform(CGAffineTransform(translationX: look.x * info.moveX, y: look.y * info.moveY))
        }
        CATransaction.commit()
    }
}

/// The character in settings.
struct BuddyPreview: NSViewRepresentable {
    let id: String
    func makeNSView(context: Context) -> BuddyView {
        let v = BuddyView(frame: .zero)
        v.clickable = true
        return v
    }
    func updateNSView(_ view: BuddyView, context: Context) { view.show(BuddyCharacter.all.first { $0.id == id }) }
}
