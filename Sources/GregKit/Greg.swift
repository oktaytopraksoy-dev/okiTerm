// Swift port of greg's eye renderer: https://github.com/zak799/greg
//
// MIT License
// Copyright (c) 2026 Zak
// Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
// associated documentation files (the "Software"), to deal in the Software without restriction,
// including without limitation the rights to use, copy, modify, merge, publish, distribute,
// sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions: The above copyright notice and this
// permission notice shall be included in all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.

import AppKit
import CoreText

public struct RGB: Equatable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    public func scaled(_ k: Double) -> RGB { RGB((r * k).rounded(.down), (g * k).rounded(.down), (b * k).rounded(.down)) }
}

public enum Greg {
    public static let chars = Array(" .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$")

    /// greg's iris presets: name, inner, middle (outer = middle * 0.55).
    public static let colors: [(name: String, inner: RGB, mid: RGB)] = [
        ("mavi", RGB(105, 145, 195), RGB(35, 90, 155)),
        ("yeşil", RGB(130, 175, 100), RGB(45, 105, 65)),
        ("kahve", RGB(190, 130, 65), RGB(95, 55, 25)),
        ("ela", RGB(185, 155, 75), RGB(65, 105, 65)),
        ("gri", RGB(170, 180, 190), RGB(75, 90, 110)),
        ("mor", RGB(160, 110, 190), RGB(75, 40, 110)),
        ("kırmızı", RGB(185, 85, 85), RGB(100, 25, 35)),
    ]

    private static let skinDark = RGB(48, 32, 26), skinMid = RGB(135, 92, 74), skinHigh = RGB(210, 158, 132)
    private static let lash = RGB(18, 12, 10), scleraShadow = RGB(68, 72, 86), scleraBright = RGB(248, 246, 242)
    private static let caruncle = RGB(185, 95, 90), vein = RGB(185, 85, 85)

    public static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { max(lo, min(hi, v)) }

    public static func smoothstep(_ e0: Double, _ e1: Double, _ v: Double) -> Double {
        let t = clamp((v - e0) / (e1 - e0))
        return t * t * (3 - 2 * t)
    }

    public static func lerp(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        let t = clamp(t)
        return RGB((a.r + (b.r - a.r) * t).rounded(.towardZero), (a.g + (b.g - a.g) * t).rounded(.towardZero),
                   (a.b + (b.b - a.b) * t).rounded(.towardZero))
    }

    /// One frame as rows of (character, color). Same math as greg's generate_eye().
    public static func frame(width: Int, height: Int, lookX: Double, lookY: Double, blink: Double,
                      pupilScale: Double, iris: (inner: RGB, mid: RGB),
                      style: EyeStyle? = nil, spin: Double = 0) -> [[(Character, RGB)]] {
        // Spelled-out types and small steps: older Swift compilers give up on these as one expression.
        let aspect: Double = 2.0
        let w = Double(width), h = Double(height)
        let xScale: Double = w / (h * aspect)
        let nx: [Double] = (0..<width).map { (i: Int) -> Double in
            let unit: Double = Double(i) / (w - 1)
            return (unit * 2 - 1) * xScale
        }
        let ny: [Double] = (0..<height).map { (i: Int) -> Double in
            let unit: Double = Double(i) / (h - 1)
            return unit * 2 - 1
        }
        let irisOuter = iris.mid.scaled(0.55)

        let upperOpening = clamp(blink * 0.62, 0.015, 0.70)
        let lowerOpening = clamp(blink * 0.54, 0.015, 0.60)
        let gazeX = lookX * 0.48, gazeY = lookY * 0.28
        let spinCos = cos(spin), spinSin = sin(spin)
        let irisR = style?.radius ?? 0.51, white = style?.sclera ?? scleraBright
        // A quarter of a cell each way: four samples per cell keep pattern edges smooth.
        let sx = 0.5 / Double(height) / 2, sy = 0.5 / Double(height)
        let pupilR = 0.19 * pupilScale, pupilR2 = pupilR * pupilR

        return ny.map { y in
            nx.map { x -> (Character, RGB) in
                let xn = x / 1.32
                let arch = max(0, 1 - xn * xn)
                let tilt = -0.04 * x
                let upper = -upperOpening * arch + tilt
                let lower = lowerOpening * arch + tilt
                var color: RGB
                var brightness: Double

                if y < upper || y > lower || abs(xn) > 1 {
                    // Skin, lid, lashes.
                    let lidDistance = abs(xn) <= 1 ? (y < upper ? upper - y : y - lower) : hypot(abs(x) - 1.32, y - tilt)
                    if y < upper && abs(xn) < 0.95 && lidDistance < 0.085 && sin(x * 36 + y * 18) > 0.15 {
                        color = lash
                        brightness = 0.85
                    } else {
                        let crease = abs(y - upper + 0.16 * arch)
                        let creaseShadow = y < upper && abs(xn) < 0.92 ? 1 - smoothstep(0, 0.055, crease) : 0
                        let orbital = clamp(1 - (x * x * 0.32 + y * y * 0.65))
                        let brow = smoothstep(-0.25, -0.85, y) * 0.55
                        let cheek = smoothstep(0.25, 0.75, y) * (1 - abs(xn) * 0.6) * 0.35
                        let lidHighlight = (1 - smoothstep(0, 0.09, lidDistance)) * 0.25
                        let tone = clamp(orbital * 0.75 - brow - creaseShadow * 0.45 + cheek + lidHighlight)
                        color = tone < 0.5 ? lerp(skinDark, skinMid, tone * 2) : lerp(skinMid, skinHigh, (tone - 0.5) * 2)
                        brightness = clamp(0.12 + tone * 0.78)
                        if let lids = style?.lids {
                            let amount = 1 - smoothstep(0.10, 0.34, lidDistance)
                            color = lerp(color, lids.scaled(min(1, 0.55 + tone * 0.6)), amount)
                        }
                    }
                } else {
                    // Eyeball.
                    let px = x - gazeX, py = y - gazeY
                    let d2 = px * px + py * py
                    let upperShadow = 1 - smoothstep(0, 0.25, y - upper)
                    let lowerAO = (1 - smoothstep(0, 0.12, lower - y)) * 0.38
                    let sphere0 = clamp(px * px * 0.38 + py * py * 0.68)
                    let socket = clamp(x * x * 0.18 + y * y * 0.28)
                    let sphere = pow(max(0, 1 - clamp(sphere0 * 0.78 + socket * 0.22)), 0.75)
                    // Patterns get one small highlight near the edge, so it doesn't cover the design.
                    let hx = px + (style == nil ? 0.13 : 0.30), hy = py + (style == nil ? 0.11 : 0.27)

                    if hx * hx + hy * hy < (style == nil ? 0.0055 : 0.0028) {
                        color = RGB(255, 255, 255); brightness = 0.99
                    } else if style == nil && (px - 0.11) * (px - 0.11) + (py - 0.10) * (py - 0.10) < 0.0018 {
                        color = RGB(210, 225, 235); brightness = 0.82
                    } else if let style, d2 < irisR * irisR {
                        var sum = RGB(0, 0, 0)
                        for (ox, oy) in [(-sx, -sy), (sx, -sy), (-sx, sy), (sx, sy)] {
                            let u = (px + ox) / irisR, v = (py + oy) / irisR
                            let c = style.paint(u * spinCos + v * spinSin, v * spinCos - u * spinSin)
                            sum = RGB(sum.r + c.r / 4, sum.g + c.g / 4, sum.b + c.b / 4)
                        }
                        let shading = clamp((1 - upperShadow * 0.5) * (1 - lowerAO * 0.5))
                        color = sum.scaled(shading)
                        // Dense characters for bright colors, sparse for black, so patterns read as shapes.
                        brightness = clamp(0.06 + max(sum.r, sum.g, sum.b) / 255 * shading * 0.92)
                    } else if style == nil && d2 < pupilR2 {
                        color = RGB(8, 8, 10); brightness = 0.06
                    } else if style == nil && d2 < 0.2601 {
                        let dist = d2.squareRoot()
                        let angle = atan2(py, px)
                        let fibers = clamp(0.5 + 0.32 * sin(angle * 28 + sin(dist * 22) * 1.6)
                                           + 0.18 * sin(angle * 64 - dist * 18))
                        let pos = clamp((dist - pupilR) / (0.51 - pupilR))
                        color = pos < 0.32 ? lerp(iris.inner, iris.mid, pos / 0.32)
                                           : lerp(iris.mid, irisOuter, smoothstep(0.32, 1, pos))
                        let shading = clamp((0.55 + 0.65 * fibers) * (1 - upperShadow * 0.62) * (1 - lowerAO * 0.5))
                        color = color.scaled(shading)
                        brightness = clamp(0.22 + shading * 0.72)
                    } else {
                        color = lerp(white, caruncle, smoothstep(-0.98, -1.28, x) * 0.65)
                        let veinStrength = smoothstep(0.55, 1.15, abs(x))
                        let veinIntensity = max(0, sin(y * 42 + sin(x * 14) * 2.5) - 0.82) * 5.5 * veinStrength
                        if veinIntensity > 0 { color = lerp(color, vein, clamp(veinIntensity * 0.6)) }
                        let glow = (1 - smoothstep(irisR, irisR + 0.27, d2.squareRoot())) * 0.12
                        let shading = clamp((sphere + glow) * (1 - upperShadow * 0.58) * (1 - lowerAO))
                        color = lerp(style == nil ? scleraShadow : white.scaled(0.3), color, shading)
                        brightness = clamp(0.18 + shading * 0.78)
                    }
                }
                return (chars[Int(brightness * Double(chars.count - 1))], color)
            }
        }
    }
}

// MARK: - Live view

/// Draws greg's eye. It looks at the mouse anywhere on screen; click it to blink.
public final class GregNSView: NSView {
    public let cols: Int, rows: Int
    private let font: NSFont
    private let cell: NSSize
    private let fps: Double

    public var iris = Greg.colors[1]
    /// nil = greg's natural iris in `iris` colors.
    public var style: EyeStyle?
    private var spinStart: Double?
    private var timer: Timer?
    private var x = 0.0, y = 0.0
    private var blinkStart: Double?
    private let start = CACurrentMediaTime()
    private var lines: [CTLine] = []
    private var colors: [Int: CGColor] = [:]
    private var lastMouse = NSPoint.zero
    private var idleTick = false

    public init(cols: Int, rows: Int, fontSize: Double, fps: Double = 60) {
        self.cols = cols
        self.rows = rows
        self.fps = fps
        font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        // 1:2 cell shape, matching greg's aspect ratio 2.0.
        cell = NSSize(width: ("M" as NSString).size(withAttributes: [.font: font]).width, height: fontSize * 1.2)
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }
    public override var intrinsicContentSize: NSSize {
        NSSize(width: cell.width * Double(cols), height: cell.height * Double(rows))
    }

    public override func viewDidMoveToWindow() {
        timer?.invalidate()
        guard window != nil else { return }
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    public override func mouseDown(with event: NSEvent) {
        blinkStart = CACurrentMediaTime()
        if style?.spins == true { spinStart = blinkStart }
    }

    private func tick() {
        guard let window else { return }
        if !lines.isEmpty {
            if !NSApp.isActive && blinkStart == nil && spinStart == nil { return } // paused in the background
            if !window.occlusionState.contains(.visible) { return } // fully covered: nothing to draw
        }
        let now = CACurrentMediaTime()

        // Target: mouse position relative to the eye's center, scaled to the window size.
        let area = window.frame
        let mouse = NSEvent.mouseLocation
        let center = window.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil))
        let tx = Greg.clamp((mouse.x - center.x) / (area.width / 2), -1, 1)
        let ty = Greg.clamp((center.y - mouse.y) / (area.height / 2), -1, 1)
        // Mouse still and eye settled: half frame rate (the micro-movement is subtle anyway).
        let idle = mouse == lastMouse && abs(tx - x) < 0.01 && abs(ty - y) < 0.01 && blinkStart == nil && spinStart == nil
        lastMouse = mouse
        idleTick.toggle()
        if idle && idleTick && !lines.isEmpty { return }
        x += (tx - x) * 0.18
        y += (ty - y) * 0.18

        let t = now - start
        let cycle = t.truncatingRemainder(dividingBy: 4.6)
        let auto = cycle > 4.32 ? abs(cos((cycle - 4.32) / 0.28 * .pi)) : 1
        var manual = 1.0
        if let b = blinkStart {
            let p = (now - b) / 0.18
            if p >= 1 { blinkStart = nil } else { manual = Greg.smoothstep(0, 1, abs(p * 2 - 1)) }
        }

        var spin = 0.0
        if let s = spinStart {
            let p = (now - s) / 1.1
            if p >= 1 { spinStart = nil } else { spin = Greg.smoothstep(0, 1, p) * 2 * .pi }
        }

        let frame = Greg.frame(width: cols, height: rows,
                               lookX: x + sin(t * 7.3) * 0.015, lookY: y + cos(t * 5.9) * 0.015,
                               blink: min(auto, manual), pupilScale: 1 + 0.08 * sin(t * 1.4),
                               iris: (iris.inner, iris.mid), style: style, spin: spin)
        lines = frame.map(line)
        needsDisplay = true
    }

    /// One row as a CTLine. Colors are rounded to 32 levels per channel so neighbouring cells share
    /// a run: ~3x cheaper to draw than one attributed run per character, looks the same.
    private func line(_ row: [(Character, RGB)]) -> CTLine {
        let out = NSMutableAttributedString()
        var run = ""
        var key = -1
        func flush() {
            guard !run.isEmpty, let color = colors[key] else { return }
            out.append(NSAttributedString(string: run, attributes: [.font: font, .foregroundColor: color]))
            run = ""
        }
        for (ch, c) in row {
            // Parenthesised: in Swift << binds tighter than /, which zeroed red and green before.
            let k = (Int(c.r) / 8) << 10 | (Int(c.g) / 8) << 5 | Int(c.b) / 8
            if k != key {
                flush()
                key = k
                if colors[k] == nil {
                    func ch(_ v: Int) -> Double { (Double(v & 31) * 8 + 4) / 255 }
                    colors[k] = CGColor(srgbRed: ch(k >> 10), green: ch(k >> 5), blue: ch(k), alpha: 1)
                }
            }
            run.append(ch)
        }
        flush()
        return CTLineCreateWithAttributedString(out)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1) // view is flipped
        let baseline = cell.height - (cell.height - font.ascender + font.descender) / 2 + font.descender
        for (i, line) in lines.enumerated() {
            ctx.textPosition = CGPoint(x: 0, y: Double(i) * cell.height + baseline)
            CTLineDraw(line, ctx)
        }
    }
}
