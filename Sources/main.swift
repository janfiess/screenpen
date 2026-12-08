import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var toolbar: ToolbarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        OverlayManager.shared.setup()

        toolbar = ToolbarController()
        Actions.toolbar = toolbar
        toolbar.show()

        let colorPanel = NSColorPanel.shared
        colorPanel.level = .aboveToolbar
        colorPanel.hidesOnDeactivate = false
        colorPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        registerHotKeys()
        setupStatusItem()
    }

    private func registerHotKeys() {
        let hk = HotKeys.shared
        hk.register(keyCode: kVK_ANSI_D) { Actions.toggleDrawings() }
        hk.register(keyCode: kVK_ANSI_P) { Actions.toggleToolbar() }
        hk.register(keyCode: kVK_ANSI_E) { Actions.clearAll() }
        hk.register(keyCode: kVK_ANSI_A) { Actions.toggleCursorMode() }
        hk.register(keyCode: kVK_ANSI_Z) { Actions.undo() }
        hk.register(keyCode: kVK_ANSI_S) { Actions.screenshot() }
        hk.register(keyCode: kVK_ANSI_S, modifiers: optionKey | shiftKey | controlKey) { Actions.regionScreenshot() }
    }

    // MARK: Menu bar item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "Screenpen")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let st = AppState.shared
        func item(_ title: String, _ key: String, _ action: Selector, on: Bool = false,
                  mods: NSEvent.ModifierFlags = [.option, .shift]) {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
            mi.keyEquivalentModifierMask = mods
            mi.target = self
            mi.state = on ? .on : .off
            menu.addItem(mi)
        }
        item("Zeichnen / Maus umschalten", "a", #selector(menuToggleMode), on: st.tool != .cursor)
        item("Zeichnungen anzeigen", "d", #selector(menuToggleDrawings), on: st.drawingsVisible)
        item("Werkzeugleiste eingeklappt", "p", #selector(menuToggleToolbar), on: st.toolbarCollapsed)
        item("Rückgängig", "z", #selector(menuUndo))
        item("Alles löschen", "e", #selector(menuClear))
        item("Screenshot …", "s", #selector(menuScreenshot))
        item("Screenshot-Ausschnitt …", "s", #selector(menuRegionScreenshot), mods: [.option, .shift, .control])
        menu.addItem(.separator())
        let about = NSMenuItem(title: "Screenpen \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")",
                               action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        let quit = NSMenuItem(title: "Screenpen beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func menuToggleMode() { Actions.toggleCursorMode() }
    @objc private func menuToggleDrawings() { Actions.toggleDrawings() }
    @objc private func menuToggleToolbar() { Actions.toggleToolbar() }
    @objc private func menuUndo() { Actions.undo() }
    @objc private func menuClear() { Actions.clearAll() }
    @objc private func menuRegionScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { Actions.regionScreenshot() }
    }
    @objc private func menuScreenshot() {
        // Let the menu close before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { Actions.screenshot() }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
