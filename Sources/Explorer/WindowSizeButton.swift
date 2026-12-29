import Combine
import SwiftUI

struct WindowSizeButton: View {
    @State private var previous: NSRect?
    @State private var expanded = false

    private func fillsScreen(_ window: NSWindow, _ frame: NSRect) -> Bool {
        if window.styleMask.contains(.fullScreen) { return true }
        let rect = window.frame
        return abs(rect.minX - frame.minX) < 2 && abs(rect.minY - frame.minY) < 2
            && abs(rect.width - frame.width) < 2 && abs(rect.height - frame.height) < 2
    }

    private func toggle() {
        guard let window = NSApp.keyWindow, let frame = window.screen?.visibleFrame else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        } else if fillsScreen(window, frame) {
            let fallback = frame.insetBy(dx: frame.width * 0.1, dy: frame.height * 0.1)
            let target = previous.flatMap { frame.contains($0) ? $0 : nil } ?? fallback
            window.setFrame(target, display: true, animate: true)
        } else {
            previous = window.frame
            window.setFrame(frame, display: true, animate: true)
        }
    }

    var body: some View {
        Button(action: toggle) {
            Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 14, weight: .medium)).frame(width: 32, height: 29)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        }
        .accessibilityLabel(expanded ? "Restore window" : "Maximize window")
        .help("Maximize or restore window (⌥⌘Return)")
        .keyboardShortcut(.return, modifiers: [.option, .command])
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didMoveNotification),
                   NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification))) { event in
            guard let window = event.object as? NSWindow, window == NSApp.mainWindow,
                  let frame = window.screen?.visibleFrame else { return }
            expanded = fillsScreen(window, frame)
        }
    }
}
