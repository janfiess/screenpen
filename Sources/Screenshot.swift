import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
enum Screenshot {
    private static var busy = false

    static func take(excluding toolbar: NSWindow?) {
        guard !busy else { return }
        busy = true
        OverlayManager.shared.views.forEach { $0.commitText() }

        let previousApp = NSWorkspace.shared.frontmostApplication
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.screens[0]
        let toolbarID = toolbar.map { CGWindowID($0.windowNumber) }

        Task { @MainActor in
            defer { busy = false }
            do {
                let image = try await capture(screen: screen, sourceRect: nil, excludingWindowID: toolbarID)
                save(image, pointSize: screen.frame.size, name: "Screenpen", previousApp: previousApp)
            } catch {
                showPermissionAlert(error, previousApp: previousApp)
            }
        }
    }

    /// Let the user drag a region, then save only that part (incl. drawings, without the toolbar).
    static func takeRegion(excluding toolbar: NSWindow?) {
        guard !busy, RegionSelector.active == nil else { return }
        OverlayManager.shared.views.forEach { $0.commitText() }
        let previousApp = NSWorkspace.shared.frontmostApplication
        let toolbarID = toolbar.map { CGWindowID($0.windowNumber) }

        OverlayManager.shared.suspendMouse = true
        RegionSelector.begin { screen, rect in
            OverlayManager.shared.suspendMouse = false
            guard let screen, let rect else {
                if previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    previousApp?.activate()
                }
                return
            }
            busy = true
            Task { @MainActor in
                defer { busy = false }
                // Give the window server a moment to remove the selection layer.
                try? await Task.sleep(nanoseconds: 150_000_000)
                do {
                    let image = try await capture(screen: screen, sourceRect: rect, excludingWindowID: toolbarID)
                    save(image, pointSize: rect.size, name: "Screenpen Ausschnitt", previousApp: previousApp)
                } catch {
                    showPermissionAlert(error, previousApp: previousApp)
                }
            }
        }
    }

    private static func capture(screen: NSScreen, sourceRect: CGRect?, excludingWindowID: CGWindowID?) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID })
                ?? content.displays.first else {
            throw NSError(domain: "Screenpen", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Kein Bildschirm gefunden."])
        }
        let excluded = content.windows.filter { $0.windowID == excludingWindowID }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let config = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        if let r = sourceRect {
            config.sourceRect = r // points, top-left origin, relative to the display
            config.width = Int(r.width * scale)
            config.height = Int(r.height * scale)
        } else {
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
        }
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private static func save(_ image: CGImage, pointSize: NSSize, name: String, previousApp: NSRunningApplication?) {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"

        let panel = NSSavePanel()
        panel.title = "Screenshot speichern unter …"
        panel.prompt = "Sichern"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = "\(name) \(fmt.string(from: Date())).png"
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.level = .aboveToolbar

        OverlayManager.shared.suspendMouse = true
        NSApp.activate()
        let response = panel.runModal()
        OverlayManager.shared.suspendMouse = false

        if response == .OK, let url = panel.url {
            let rep = NSBitmapImageRep(cgImage: image)
            rep.size = pointSize // keep correct DPI (Retina = 144 dpi)
            do {
                guard let data = rep.representation(using: .png, properties: [:]) else {
                    throw NSError(domain: "Screenpen", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "PNG konnte nicht erzeugt werden."])
                }
                try data.write(to: url)
            } catch {
                let alert = NSAlert(error: error)
                alert.window.level = .aboveToolbar
                alert.runModal()
            }
        }
        if previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp?.activate()
        }
    }

    private static func showPermissionAlert(_ error: Error, previousApp: NSRunningApplication?) {
        let alert = NSAlert()
        alert.messageText = "Screenshot nicht möglich"
        alert.informativeText = """
        Screenpen braucht die Berechtigung „Bildschirm- und Systemaudioaufnahme“.

        Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- und Systemaudioaufnahme → Screenpen aktivieren. Danach Screenpen neu starten.

        (\(error.localizedDescription))
        """
        alert.addButton(withTitle: "Systemeinstellungen öffnen")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.level = .aboveToolbar
        OverlayManager.shared.suspendMouse = true
        NSApp.activate()
        let r = alert.runModal()
        OverlayManager.shared.suspendMouse = false
        if r == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        } else {
            previousApp?.activate()
        }
    }
}
