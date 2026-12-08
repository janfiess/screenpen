import AppKit

/// Full-screen selection layer: drag a rectangle to pick the screenshot region.
/// Esc or right-click cancels.
@MainActor
final class RegionSelector {
    static private(set) var active: RegionSelector?

    private var panels: [SelectionPanel] = []
    private let completion: (NSScreen?, CGRect?) -> Void

    private init(completion: @escaping (NSScreen?, CGRect?) -> Void) {
        self.completion = completion
    }

    /// `completion(screen, rect)` – rect is in points, top-left origin, relative to that screen.
    /// Both are nil when the user cancels.
    static func begin(_ completion: @escaping (NSScreen?, CGRect?) -> Void) {
        guard active == nil else { return }
        let s = RegionSelector(completion: completion)
        active = s
        s.show()
    }

    private func show() {
        for screen in NSScreen.screens {
            let p = SelectionPanel(screen: screen, owner: self)
            panels.append(p)
            p.orderFrontRegardless()
        }
        NSApp.activate()
        let mouse = NSEvent.mouseLocation
        let target = panels.first { $0.frame.contains(mouse) } ?? panels.first
        target?.makeKey()
        NSCursor.crosshair.set()
    }

    fileprivate func finish(screen: NSScreen?, rect: CGRect?) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        Self.active = nil
        NSCursor.arrow.set()
        completion(screen, rect)
    }
}

private final class SelectionPanel: NSPanel {
    init(screen: NSScreen, owner: RegionSelector) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .aboveToolbar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        let v = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.screen = screen
        v.owner = owner
        v.autoresizingMask = [.width, .height]
        contentView = v
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class SelectionView: NSView {
    weak var owner: RegionSelector?
    var screen: NSScreen?
    private var start: CGPoint?
    private var current: CGPoint?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var selection: CGRect? {
        guard let a = start, let b = current else { return nil }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            .intersection(bounds)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let p = convert(event.locationInWindow, from: nil)
        start = p
        current = p
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        if let r = selection, r.width >= 4, r.height >= 4 {
            owner?.finish(screen: screen, rect: r.integral)
        } else {
            // Plain click without dragging: start over.
            start = nil
            current = nil
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) { owner?.finish(screen: nil, rect: nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            owner?.finish(screen: nil, rect: nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { owner?.finish(screen: nil, rect: nil) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.3).cgColor)
        ctx.fill(bounds)

        guard let r = selection, r.width > 0, r.height > 0 else {
            drawLabel("Bereich für den Screenshot aufziehen  ·  Esc bricht ab",
                      at: CGPoint(x: bounds.midX, y: bounds.minY + 80), centered: true)
            return
        }
        ctx.clear(r)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.stroke(r.insetBy(dx: -0.75, dy: -0.75))
        ctx.setLineDash(phase: 0, lengths: [])

        let label = "\(Int(r.width)) × \(Int(r.height))"
        let below = r.maxY + 30 < bounds.maxY
        drawLabel(label, at: CGPoint(x: r.minX, y: below ? r.maxY + 6 : r.minY - 26), centered: false)
    }

    private func drawLabel(_ text: String, at p: CGPoint, centered: Bool) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        var box = CGRect(x: p.x, y: p.y, width: size.width + 14, height: size.height + 6)
        if centered { box.origin.x -= box.width / 2 }
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 7, y: box.minY + 3), withAttributes: attrs)
    }
}
