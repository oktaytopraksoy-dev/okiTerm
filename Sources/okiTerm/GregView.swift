import GregKit
import SwiftUI

/// greg's eye in okiTerm: big (120×48 cells at 10pt ≈ 720×576 px), 60 fps, paused in background.
struct GregView: NSViewRepresentable {
    let colorIndex: Int
    func makeNSView(context: Context) -> GregNSView { GregNSView(cols: 120, rows: 48, fontSize: 10) }
    func updateNSView(_ view: GregNSView, context: Context) {
        view.iris = Greg.colors[colorIndex.clamped(0, Greg.colors.count - 1)]
    }
}
