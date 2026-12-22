import AppKit
import SwiftUI

/// Runs `action` once the current SwiftUI action has returned. termConfirm must not be called from inside one:
/// SwiftUI queues the dialog's button actions behind it, so neither button nor Return/Esc would ever fire.
/// RunLoop, not DispatchQueue.main: the main queue does not drain while a modal runs inside one of its blocks.
@MainActor
func afterUIEvent(_ action: @escaping @MainActor () -> Void) {
    RunLoop.main.perform { MainActor.assumeIsolated { action() } }
}

/// Terminal-styled yes/no dialog in place of NSAlert. Blocks like runModal; true = confirmed.
/// Return = ok, Esc = cancel. From a SwiftUI button, wrap the call in afterUIEvent.
@MainActor
func termConfirm(_ title: String, detail: String, ok: String) -> Bool {
    var result = false
    // Titled (not borderless) so it can become key and gets system rounded corners; title bar hidden.
    let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(b)?.isHidden = true }
    panel.backgroundColor = Theme.background
    panel.appearance = NSAppearance(named: Theme.current.light ? .aqua : .darkAqua)
    panel.isMovableByWindowBackground = true

    let view = NSHostingView(rootView: ConfirmView(title: title, detail: detail, ok: ok) { result = $0; NSApp.stopModal() })
    panel.contentView = view
    panel.setContentSize(view.fittingSize)
    if let parent = NSApp.keyWindow ?? NSApp.mainWindow {
        let f = parent.frame, s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2))
    } else {
        panel.center()
    }
    panel.hidesOnDeactivate = false // NSPanel default would hide it while runModal still blocks
    NSApp.activate(ignoringOtherApps: true)
    NSApp.runModal(for: panel)
    panel.orderOut(nil)
    return result
}

private struct ConfirmView: View {
    let title, detail, ok: String
    let finish: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (Text("› ").foregroundColor(Ansi.red) + Text(title).foregroundColor(Ansi.white)).font(Ansi.font.bold())
            Text(detail).foregroundStyle(Ansi.dim).font(.system(size: 13, design: .monospaced))
            HStack(spacing: 10) {
                Spacer()
                button(L("Vazgeç", "Cancel"), Ansi.text) { finish(false) }.keyboardShortcut(.cancelAction)
                button(ok, Ansi.red) { finish(true) }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .padding(22)
        .padding(.top, 6)
        .frame(width: 400, alignment: .leading)
        // No own border/background: the titled panel already draws rounded corners, edge and Theme.background.
    }

    private func button(_ label: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Ansi.font)
                .foregroundStyle(color)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(0.6)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
