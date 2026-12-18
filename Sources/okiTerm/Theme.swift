import AppKit
import SwiftTerm

/// okiTerm's look: black background, white text, vivid ANSI colors.
enum Theme {
    static let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular) // side panel, tab bar

    /// Terminal text size, changed with ⌘+ / ⌘- / ⌘0 and kept across launches.
    static var termFont: NSFont {
        let size = UserDefaults.standard.double(forKey: "fontSize")
        return .monospacedSystemFont(ofSize: size > 0 ? size : font.pointSize, weight: .regular)
    }

    static func zoom(_ delta: CGFloat?, terms: [TerminalView]) {
        let size = delta.map { (termFont.pointSize + $0).clamped(9, 36) } ?? font.pointSize
        UserDefaults.standard.set(Double(size), forKey: "fontSize")
        for t in terms { t.font = termFont }
    }

    /// The 16 ANSI colors: normal 0-7, then bright 8-15.
    static let palette: [UInt32] = [
        0x2B2B2B, 0xFF4D5E, 0x3DF58B, 0xFFE14D, 0x3DA9FF, 0xFF5EE0, 0x3DF5F0, 0xE8E8E8,
        0x6E6E6E, 0xFF7A87, 0x7CFFAD, 0xFFF07A, 0x7CC4FF, 0xFF8CEB, 0x7CFFFA, 0xFFFFFF,
    ]

    static func apply(to term: TerminalView) {
        term.font = termFont
        term.nativeBackgroundColor = .black
        term.nativeForegroundColor = .white
        term.caretColor = NSColor(hex: 0x3DA9FF)
        term.selectedTextBackgroundColor = NSColor(hex: 0x3DA9FF).withAlphaComponent(0.35)
        term.installColors(palette.map {
            Color(red8: UInt16($0 >> 16 & 0xFF), green8: UInt16($0 >> 8 & 0xFF), blue8: UInt16($0 & 0xFF))
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
