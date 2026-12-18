// Draws okiTerm's icon and writes Icon/AppIcon.icns. Run: swift Icon/make-icon.swift
import AppKit

func png(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size)
    // macOS icon grid: 824/1024 body, centered, ~22% corner radius.
    let body = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.805, height: s * 0.805)
    let path = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    NSColor.black.setFill(); path.fill()
    NSColor(white: 0.25, alpha: 1).setStroke(); path.lineWidth = s * 0.008; path.stroke()
    let font = NSFont.monospacedSystemFont(ofSize: s * 0.34, weight: .bold)
    let text = NSMutableAttributedString(string: ">", attributes: [.font: font, .foregroundColor: NSColor(srgbRed: 0.24, green: 0.96, blue: 0.94, alpha: 1)])
    text.append(NSAttributedString(string: "_", attributes: [.font: font, .foregroundColor: NSColor(srgbRed: 1, green: 0.37, blue: 0.88, alpha: 1)]))
    let ts = text.size()
    text.draw(at: NSPoint(x: (s - ts.width) / 2, y: (s - ts.height) / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Icon")
let set = dir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! png(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", dir.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print("wrote \(dir.path)/AppIcon.icns")
