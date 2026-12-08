import AppKit

@MainActor
enum Actions {
    static var toolbar: ToolbarController?

    static func toggleDrawings() { AppState.shared.drawingsVisible.toggle() }
    static func toggleToolbar() { AppState.shared.toolbarCollapsed.toggle() }
    static func clearAll() { OverlayManager.shared.clearAll() }
    static func undo() { OverlayManager.shared.undo() }
    static func toggleCursorMode() { AppState.shared.toggleCursorMode() }
    static func screenshot() { Screenshot.take(excluding: toolbar?.panel) }
    static func regionScreenshot() { Screenshot.takeRegion(excluding: toolbar?.panel) }

    static func openColorPanel() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = AppState.shared.color
        panel.setTarget(ColorPanelTarget.shared)
        panel.setAction(#selector(ColorPanelTarget.colorChanged(_:)))
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
    }
}

@MainActor
final class ColorPanelTarget: NSObject {
    static let shared = ColorPanelTarget()
    @objc func colorChanged(_ sender: NSColorPanel) {
        AppState.shared.color = sender.color.usingColorSpace(.sRGB) ?? AppState.defaultColor
    }
}
