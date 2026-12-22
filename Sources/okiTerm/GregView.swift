import GregKit
import SwiftUI

/// greg's eye in okiTerm: big (120×48 cells at 10pt ≈ 720×576 px), 60 fps, paused in background.
struct GregView: NSViewRepresentable {
    let colorIndex: Int
    /// EyeStyle id; "" = natural eye in the chosen color.
    let style: String
    var cols = 120, rows = 48, fontSize = 10.0
    func makeNSView(context: Context) -> GregNSView { GregNSView(cols: cols, rows: rows, fontSize: fontSize) }
    func updateNSView(_ view: GregNSView, context: Context) {
        view.iris = Greg.colors[colorIndex.clamped(0, Greg.colors.count - 1)]
        view.style = EyeStyle.named(style)
    }
}
