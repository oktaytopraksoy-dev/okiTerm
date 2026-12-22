import AppKit
import SwiftTerm

/// A terminal color scheme: background, text, and the 16 ANSI colors (normal 0-7, then bright 8-15).
struct Scheme {
    let name: String, bg: UInt32, fg: UInt32, palette: [UInt32]
    /// Light background: okiTerm's own UI switches to dark text (see Ansi).
    var light: Bool { (bg >> 16 & 0xFF) + (bg >> 8 & 0xFF) + (bg & 0xFF) > 384 }
}

/// okiTerm's look: font, color scheme (picked in settings, kept across launches).
enum Theme {
    static let schemes = [
        Scheme(name: "okiTerm", bg: 0x000000, fg: 0xFFFFFF, palette: [
            0x2B2B2B, 0xFF4D5E, 0x3DF58B, 0xFFE14D, 0x3DA9FF, 0xFF5EE0, 0x3DF5F0, 0xE8E8E8,
            0x6E6E6E, 0xFF7A87, 0x7CFFAD, 0xFFF07A, 0x7CC4FF, 0xFF8CEB, 0x7CFFFA, 0xFFFFFF]),
        Scheme(name: "Dracula", bg: 0x282A36, fg: 0xF8F8F2, palette: [
            0x21222C, 0xFF5555, 0x50FA7B, 0xF1FA8C, 0xBD93F9, 0xFF79C6, 0x8BE9FD, 0xF8F8F2,
            0x6272A4, 0xFF6E6E, 0x69FF94, 0xFFFFA5, 0xD6ACFF, 0xFF92DF, 0xA4FFFF, 0xFFFFFF]),
        Scheme(name: "Nord", bg: 0x2E3440, fg: 0xD8DEE9, palette: [
            0x3B4252, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x88C0D0, 0xE5E9F0,
            0x4C566A, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x8FBCBB, 0xECEFF4]),
        Scheme(name: "Gruvbox", bg: 0x282828, fg: 0xEBDBB2, palette: [
            0x282828, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xA89984,
            0x928374, 0xFB4934, 0xB8BB26, 0xFABD2F, 0x83A598, 0xD3869B, 0x8EC07C, 0xEBDBB2]),
        Scheme(name: "Tokyo Night", bg: 0x1A1B26, fg: 0xC0CAF5, palette: [
            0x15161E, 0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF, 0xA9B1D6,
            0x414868, 0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF, 0xC0CAF5]),
        Scheme(name: "Catppuccin Mocha", bg: 0x1E1E2E, fg: 0xCDD6F4, palette: [
            0x45475A, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xBAC2DE,
            0x585B70, 0xF38BA8, 0xA6E3A1, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0x94E2D5, 0xA6ADC8]),
        Scheme(name: "One Dark", bg: 0x282C34, fg: 0xABB2BF, palette: [
            0x282C34, 0xE06C75, 0x98C379, 0xE5C07B, 0x61AFEF, 0xC678DD, 0x56B6C2, 0xABB2BF,
            0x5C6370, 0xE06C75, 0x98C379, 0xE5C07B, 0x61AFEF, 0xC678DD, 0x56B6C2, 0xFFFFFF]),
        Scheme(name: "Solarized Dark", bg: 0x002B36, fg: 0x839496, palette: [
            0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5,
            0x586E75, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xFDF6E3]),
        Scheme(name: "Monokai", bg: 0x272822, fg: 0xF8F8F2, palette: [
            0x272822, 0xF92672, 0xA6E22E, 0xF4BF75, 0x66D9EF, 0xAE81FF, 0xA1EFE4, 0xF8F8F2,
            0x75715E, 0xF92672, 0xA6E22E, 0xF4BF75, 0x66D9EF, 0xAE81FF, 0xA1EFE4, 0xF9F8F5]),
        Scheme(name: "Rosé Pine", bg: 0x191724, fg: 0xE0DEF4, palette: [
            0x26233A, 0xEB6F92, 0x31748F, 0xF6C177, 0x9CCFD8, 0xC4A7E7, 0xEBBCBA, 0xE0DEF4,
            0x6E6A86, 0xEB6F92, 0x31748F, 0xF6C177, 0x9CCFD8, 0xC4A7E7, 0xEBBCBA, 0xE0DEF4]),
        // Light. The bright colors double as okiTerm's UI colors, so they are dark enough to read on white.
        Scheme(name: "okiTerm Light", bg: 0xFFFFFF, fg: 0x1A1A1A, palette: [
            0x1A1A1A, 0xC4162A, 0x0B7A3B, 0x8A6100, 0x0B5CC4, 0xA3158C, 0x00707A, 0x5C5C5C,
            0x6E6E6E, 0xC4162A, 0x0B7A3B, 0x8A6100, 0x0B5CC4, 0xA3158C, 0x00707A, 0x3A3A3A]),
        Scheme(name: "GitHub Light", bg: 0xFFFFFF, fg: 0x1F2328, palette: [
            0x24292F, 0xCF222E, 0x116329, 0x4D2D00, 0x0969DA, 0x8250DF, 0x1B7C83, 0x6E7781,
            0x57606A, 0xA40E26, 0x1A7F37, 0x633C01, 0x0969DA, 0x8250DF, 0x1B7C83, 0x57606A]),
        Scheme(name: "Solarized Light", bg: 0xFDF6E3, fg: 0x586E75, palette: [
            0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0x657B83,
            0x7B8A8B, 0xCB2B28, 0x647300, 0x8F6C00, 0x1F74B0, 0xC02D74, 0x1F7A73, 0x586E75]),
        Scheme(name: "Catppuccin Latte", bg: 0xEFF1F5, fg: 0x4C4F69, palette: [
            0x5C5F77, 0xD20F39, 0x40A02B, 0xDF8E1D, 0x1E66F5, 0xEA76CB, 0x179299, 0x6C6F85,
            0x6C6F85, 0xD20F39, 0x2F7D1F, 0x9A5F0A, 0x1E66F5, 0xB8409A, 0x0F7077, 0x4C4F69]),
    ]

    static var current: Scheme {
        let name = UserDefaults.standard.string(forKey: "theme")
        return schemes.first { $0.name == name } ?? schemes[0]
    }
    static var palette: [UInt32] { current.palette }
    static var background: NSColor { NSColor(hex: current.bg) }

    /// Picks a scheme and repaints every terminal, window and the SwiftUI chrome.
    @MainActor static func select(_ name: String, terms: [TerminalView]) {
        UserDefaults.standard.set(name, forKey: "theme")
        for t in terms { apply(to: t); t.needsDisplay = true }
        for w in NSApp.windows { w.backgroundColor = background }
        Tabs.shared.objectWillChange.send()
        PanelModel.shared.objectWillChange.send()
    }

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


    static func apply(to term: TerminalView) {
        term.font = termFont
        let s = current
        term.nativeBackgroundColor = NSColor(hex: s.bg)
        term.nativeForegroundColor = NSColor(hex: s.fg)
        term.caretColor = NSColor(hex: s.palette[4])
        term.selectedTextBackgroundColor = NSColor(hex: s.palette[4]).withAlphaComponent(0.35)
        term.installColors(s.palette.map {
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
