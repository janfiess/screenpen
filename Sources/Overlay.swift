import AppKit
import Combine
import QuartzCore

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

extension NSWindow.Level {
    static let overlay = NSWindow.Level.screenSaver
    static let toolbar = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    static let aboveToolbar = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
}

// MARK: - Panel

final class OverlayPanel: NSPanel {
    let overlayView: OverlayView
    var allowKey = false

    init(screen: NSScreen) {
        overlayView = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .overlay
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        acceptsMouseMovedEvents = true
        overlayView.autoresizingMask = [.width, .height]
        contentView = overlayView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

// MARK: - View

final class OverlayView: NSView, NSTextViewDelegate {
    var items: [DrawItem] = []
    private var current: DrawItem?
    private var dragStart: CGPoint = .zero
    private var eraseBatch: [(OverlayView, DrawItem, Int)] = []
    private var editor: NSTextView?
    private let editorInset = NSSize(width: 4, height: 2)
    private var tracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var state: AppState { AppState.shared }
    private var manager: OverlayManager { OverlayManager.shared }

    // MARK: Cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero,
                               options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate, .mouseEnteredAndExited],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func cursorUpdate(with event: NSEvent) { applyCursor() }
    override func mouseMoved(with event: NSEvent) { applyCursor() }
    override func mouseEntered(with event: NSEvent) { applyCursor() }

    func applyCursor() {
        guard state.tool != .cursor else { return }
        Cursors.cursor(for: state.tool, color: state.color, width: CGFloat(state.width),
                       eraserRadius: state.eraserRadius).set()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if editor != nil {
            // A click outside the text field finishes the text.
            commitText()
            return
        }
        dragStart = p
        let color = state.color
        let w = CGFloat(state.width)
        switch state.tool {
        case .cursor:
            return
        case .pen, .highlighter:
            let item = DrawItem(kind: state.tool == .pen ? .pen : .highlighter, color: color, width: w)
            item.points = [p]
            current = item
        case .arrow:
            let item = DrawItem(kind: .arrow, color: color, width: w)
            item.points = [p, p]
            current = item
        case .rect:
            let item = DrawItem(kind: .rect, color: color, width: w)
            item.points = [p, p]
            current = item
        case .eraser:
            eraseBatch = []
            erase(at: p)
        case .text:
            beginText(at: p)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        var p = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)
        switch state.tool {
        case .pen, .highlighter:
            guard let c = current, let last = c.points.last else { return }
            if hypot(p.x - last.x, p.y - last.y) >= 1 { c.points.append(p) }
        case .arrow:
            guard let c = current else { return }
            if shift {
                let dx = p.x - dragStart.x, dy = p.y - dragStart.y
                let len = hypot(dx, dy)
                let ang = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
                p = CGPoint(x: dragStart.x + len * cos(ang), y: dragStart.y + len * sin(ang))
            }
            c.points[1] = p
        case .rect:
            guard let c = current else { return }
            if shift {
                let dx = p.x - dragStart.x, dy = p.y - dragStart.y
                let s = max(abs(dx), abs(dy))
                p = CGPoint(x: dragStart.x + (dx < 0 ? -s : s), y: dragStart.y + (dy < 0 ? -s : s))
            }
            c.points[1] = p
        case .eraser:
            erase(at: p)
        default:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if state.tool == .eraser, !eraseBatch.isEmpty {
            manager.pushUndo(.remove(eraseBatch))
            eraseBatch = []
        }
        if let c = current {
            current = nil
            if c.isMeaningful { manager.add(c, to: self) }
            needsDisplay = true
        }
    }

    private func erase(at p: CGPoint) {
        let r = state.eraserRadius
        var i = items.count - 1
        var changed = false
        while i >= 0 {
            if items[i].hit(p, radius: r) {
                let it = items.remove(at: i)
                eraseBatch.append((self, it, i))
                changed = true
            }
            i -= 1
        }
        if changed { needsDisplay = true }
    }

    // MARK: Text

    private func beginText(at p: CGPoint) {
        let fontSize = state.fontSize
        let color = state.color
        let attrs = DrawItem.textAttributes(fontSize: fontSize, color: color)
        let lineH = ceil(fontSize * 1.25)
        let frame = NSRect(x: p.x - editorInset.width,
                           y: p.y - lineH / 2 - editorInset.height,
                           width: 60, height: lineH + editorInset.height * 2)
        let tv = NSTextView(frame: frame)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.drawsBackground = false
        tv.font = attrs[.font] as? NSFont
        tv.textColor = color
        tv.insertionPointColor = color
        tv.typingAttributes = attrs
        tv.textContainerInset = editorInset
        tv.textContainer?.lineFragmentPadding = 0
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.heightTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                 height: CGFloat.greatestFiniteMagnitude)
        tv.minSize = frame.size
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.wantsLayer = true
        tv.layer?.borderWidth = 1
        tv.layer?.borderColor = color.withAlphaComponent(0.7).cgColor
        tv.layer?.cornerRadius = 4
        tv.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.12).cgColor
        tv.delegate = self
        addSubview(tv)
        editor = tv
        if let panel = window as? OverlayPanel {
            manager.beginTyping(in: panel)
        }
        window?.makeFirstResponder(tv)
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                DispatchQueue.main.async { self.commitText() }
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            DispatchQueue.main.async { self.commitText() }
            return true
        }
        return false
    }

    var isEditingText: Bool { editor != nil }

    func commitText() {
        guard let tv = editor else { return }
        editor = nil
        let s = tv.string
        if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let item = DrawItem(kind: .text, color: tv.textColor ?? state.color, width: CGFloat(state.width))
            item.text = s
            item.fontSize = tv.font?.pointSize ?? state.fontSize
            item.points = [CGPoint(x: tv.frame.minX + editorInset.width, y: tv.frame.minY + editorInset.height)]
            manager.add(item, to: self)
        }
        tv.delegate = nil
        tv.removeFromSuperview()
        manager.endTyping()
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)
        let now = CACurrentMediaTime()
        for item in items {
            draw(item, ctx: ctx, now: now)
        }
        if let c = current { draw(c, ctx: ctx, now: now) }
    }

    private func draw(_ item: DrawItem, ctx: CGContext, now: CFTimeInterval) {
        let a = item.alpha(at: now)
        guard a > 0 else { return }
        ctx.saveGState()
        ctx.setAlpha(a)
        item.draw(in: ctx)
        ctx.restoreGState()
    }
}

// MARK: - Cursors

enum Cursors {
    private static var cache: [String: NSCursor] = [:]

    static func cursor(for tool: Tool, color: NSColor, width: CGFloat, eraserRadius: CGFloat) -> NSCursor {
        switch tool {
        case .cursor: return .arrow
        case .text: return .iBeam
        case .arrow, .rect: return .crosshair
        case .pen, .highlighter:
            let d = tool == .highlighter ? max(10, width * 3) : width
            return dot(color: color, diameter: d)
        case .eraser:
            return ring(diameter: eraserRadius * 2)
        }
    }

    private static func key(_ parts: Any...) -> String { parts.map { "\($0)" }.joined(separator: "|") }

    static func dot(color: NSColor, diameter: CGFloat) -> NSCursor {
        let d = min(max(diameter, 6), 60)
        let k = key("dot", color.description, d)
        if let c = cache[k] { return c }
        let size = d + 4
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let circle = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
            color.setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.6).setStroke()
            circle.lineWidth = 1
            circle.stroke()
            let inner = NSBezierPath(ovalIn: r.insetBy(dx: 3, dy: 3))
            NSColor.white.withAlphaComponent(0.8).setStroke()
            inner.lineWidth = 0.8
            inner.stroke()
            return true
        }
        let c = NSCursor(image: img, hotSpot: NSPoint(x: size / 2, y: size / 2))
        cache[k] = c
        return c
    }

    static func ring(diameter: CGFloat) -> NSCursor {
        let d = min(max(diameter, 10), 120)
        let k = key("ring", d)
        if let c = cache[k] { return c }
        let size = d + 4
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let circle = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
            NSColor.white.withAlphaComponent(0.25).setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.7).setStroke()
            circle.lineWidth = 2
            circle.stroke()
            NSColor.white.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        let c = NSCursor(image: img, hotSpot: NSPoint(x: size / 2, y: size / 2))
        cache[k] = c
        return c
    }
}

// MARK: - Manager

enum UndoAction {
    case add(OverlayView, DrawItem)
    case remove([(OverlayView, DrawItem, Int)])
    case clear([(OverlayView, [DrawItem])])
}

@MainActor
final class OverlayManager: NSObject {
    static let shared = OverlayManager()

    private(set) var overlays: [CGDirectDisplayID: OverlayPanel] = [:]
    private var undoStack: [UndoAction] = []
    private var fadeTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var previousApp: NSRunningApplication?
    /// Temporarily let clicks pass through (e.g. while the save dialog is open).
    var suspendMouse = false { didSet { applyState() } }

    var views: [OverlayView] { overlays.values.map(\.overlayView) }

    func setup() {
        rebuild()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        AppState.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyState() }
            .store(in: &cancellables)
    }

    func rebuild() {
        var newMap: [CGDirectDisplayID: OverlayPanel] = [:]
        for screen in NSScreen.screens {
            let id = screen.displayID
            if let existing = overlays[id] {
                existing.setFrame(screen.frame, display: true)
                newMap[id] = existing
            } else {
                newMap[id] = OverlayPanel(screen: screen)
            }
        }
        for (id, panel) in overlays where newMap[id] == nil {
            panel.orderOut(nil)
        }
        overlays = newMap
        applyState()
    }

    func applyState() {
        let st = AppState.shared
        if st.tool != .text || !st.drawingsVisible {
            views.forEach { $0.commitText() }
        }
        let passThrough = st.tool == .cursor || !st.drawingsVisible || suspendMouse
        for panel in overlays.values {
            panel.ignoresMouseEvents = passThrough
            if st.drawingsVisible {
                if !panel.isVisible { panel.orderFrontRegardless() }
            } else {
                panel.orderOut(nil)
            }
        }
        if passThrough {
            NSCursor.arrow.set()
        } else {
            // Update the cursor on the screen under the mouse.
            let loc = NSEvent.mouseLocation
            overlays.values.first { $0.frame.contains(loc) }?.overlayView.applyCursor()
        }
    }

    // MARK: Items & undo

    func add(_ item: DrawItem, to view: OverlayView) {
        let st = AppState.shared
        if st.fadeEnabled {
            item.fadeStart = CACurrentMediaTime() + st.fadeDuration
            startFadeTimer()
        }
        view.items.append(item)
        undoStack.append(.add(view, item))
        trimUndo()
        view.needsDisplay = true
    }

    func pushUndo(_ action: UndoAction) {
        undoStack.append(action)
        trimUndo()
    }

    private func trimUndo() {
        if undoStack.count > 300 { undoStack.removeFirst(undoStack.count - 300) }
    }

    func undo() {
        views.forEach { $0.commitText() }
        while let action = undoStack.popLast() {
            switch action {
            case .add(let v, let it):
                if let i = v.items.firstIndex(where: { $0 === it }) {
                    v.items.remove(at: i)
                    v.needsDisplay = true
                    return
                }
                // Item already faded away – undo the next action instead.
            case .remove(let batch):
                for (v, it, i) in batch.reversed() {
                    revive(it)
                    v.items.insert(it, at: min(i, v.items.count))
                    v.needsDisplay = true
                }
                return
            case .clear(let saved):
                for (v, its) in saved {
                    its.forEach(revive)
                    v.items = its + v.items
                    v.needsDisplay = true
                }
                return
            }
        }
    }

    private func revive(_ item: DrawItem) {
        if item.fadeStart != nil {
            item.fadeStart = CACurrentMediaTime() + AppState.shared.fadeDuration
            startFadeTimer()
        }
    }

    func clearAll() {
        views.forEach { $0.commitText() }
        var saved: [(OverlayView, [DrawItem])] = []
        for v in views where !v.items.isEmpty {
            saved.append((v, v.items))
            v.items = []
            v.needsDisplay = true
        }
        if !saved.isEmpty { pushUndo(.clear(saved)) }
    }

    // MARK: Fading

    private func startFadeTimer() {
        guard fadeTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        fadeTimer = t
    }

    private func fadeTick() {
        let now = CACurrentMediaTime()
        var pending = false
        for v in views {
            var changed = false
            v.items.removeAll { item in
                if item.alpha(at: now) <= 0 { changed = true; return true }
                return false
            }
            for item in v.items {
                if let fs = item.fadeStart {
                    pending = true
                    if now >= fs { changed = true }
                }
            }
            if changed { v.needsDisplay = true }
        }
        if !pending {
            fadeTimer?.invalidate()
            fadeTimer = nil
        }
    }

    // MARK: Keyboard focus for the text tool

    func beginTyping(in panel: OverlayPanel) {
        if previousApp == nil {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previousApp = front
            }
        }
        panel.allowKey = true
        NSApp.activate()
        panel.makeKey()
    }

    func endTyping() {
        guard overlays.values.contains(where: { $0.allowKey }) else { return }
        for p in overlays.values {
            p.allowKey = false
            if p.isKeyWindow { p.resignKey() }
        }
        previousApp?.activate()
        previousApp = nil
    }
}
