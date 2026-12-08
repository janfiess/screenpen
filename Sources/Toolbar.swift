import AppKit
import Combine
import SwiftUI

final class ToolbarPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .toolbar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        becomesKeyOnlyIfNeeded = true
    }

    // Never take keyboard focus away from the app you are working in.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class ToolbarController {
    let panel = ToolbarPanel()
    private let hosting: FirstMouseHostingView<ToolbarView>
    private var cancellables = Set<AnyCancellable>()
    /// Bottom-left corner the bar is anchored to (updated when the user drags it).
    private var anchor = NSPoint.zero
    private var isResizing = false

    init() {
        hosting = FirstMouseHostingView(rootView: ToolbarView(state: .shared))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isResizing else { return }
                self.anchor = self.panel.frame.origin
            }
        }
        AppState.shared.$toolbarCollapsed
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resize() }
            .store(in: &cancellables)
    }

    func show() {
        let screen = NSScreen.screens.first ?? NSScreen.main!
        let vf = screen.visibleFrame
        anchor = NSPoint(x: vf.minX + 16, y: vf.minY + 16)
        resize()
        panel.orderFrontRegardless()
    }

    /// Resize around the bottom-left corner so the bar stays anchored there.
    private func resize() {
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize
        if size.width < 1 || size.height < 1 { size = hosting.intrinsicContentSize }
        isResizing = true
        panel.setFrame(NSRect(origin: anchor, size: size), display: true)
        isResizing = false
    }
}

// MARK: - SwiftUI

struct ToolbarView: View {
    @ObservedObject var state: AppState

    private let drawingTools: [Tool] = [.pen, .highlighter, .arrow, .rect, .text, .eraser]

    var body: some View {
        Group {
            if state.toolbarCollapsed { collapsed } else { expanded }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(white: 0.11).opacity(0.94))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var collapsed: some View {
        Button { state.toolbarCollapsed = false } label: {
            ZStack {
                Circle().fill(Color(nsColor: state.color)).frame(width: 26, height: 26)
                Image(systemName: state.tool.symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.75))
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Werkzeugleiste ausklappen – ⌥⇧P")
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ToolButton(symbol: Tool.cursor.symbol, help: Tool.cursor.title,
                           selected: state.tool == .cursor) { state.tool = .cursor }
                Divider().frame(height: 20).padding(.horizontal, 2)
                ForEach(drawingTools, id: \.self) { tool in
                    ToolButton(symbol: tool.symbol, help: tool.title, selected: state.tool == tool) {
                        state.tool = tool
                    }
                }
                Divider().frame(height: 20).padding(.horizontal, 2)
                ToolButton(symbol: "arrow.uturn.backward", help: "Rückgängig – ⌥⇧Z") {
                    Actions.undo()
                }
                ToolButton(symbol: "trash", help: "Alles löschen – ⌥⇧E") {
                    Actions.clearAll()
                }
                ToolButton(symbol: "camera", help: "Screenshot – ⌥⇧S") {
                    Actions.screenshot()
                }
                ToolButton(symbol: "camera.viewfinder", help: "Screenshot-Ausschnitt – ⌃⌥⇧S") {
                    Actions.regionScreenshot()
                }
                ToolButton(symbol: state.drawingsVisible ? "eye" : "eye.slash",
                           help: "Zeichnungen ein-/ausblenden – ⌥⇧D",
                           selected: !state.drawingsVisible) {
                    Actions.toggleDrawings()
                }
                ToolButton(symbol: "chevron.down.circle", help: "Werkzeugleiste einklappen – ⌥⇧P") {
                    state.toolbarCollapsed = true
                }
            }

            HStack(spacing: 6) {
                ForEach(Array(AppState.palette.enumerated()), id: \.offset) { _, c in
                    Swatch(color: c, selected: isSame(c, state.color)) { state.color = c }
                }
                Button { Actions.openColorPanel() } label: {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                              center: .center))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                        .padding(2)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Eigene Farbe …")

                Divider().frame(height: 20).padding(.horizontal, 2)

                ZStack {
                    Circle()
                        .fill(Color(nsColor: state.color))
                        .frame(width: min(CGFloat(state.width), 20), height: min(CGFloat(state.width), 20))
                }
                .frame(width: 22, height: 22)
                Slider(value: $state.width, in: 1...30)
                    .controlSize(.small)
                    .frame(width: 90)
                    .help("Konturstärke: \(Int(state.width)) pt")

                Divider().frame(height: 20).padding(.horizontal, 2)

                ToolButton(symbol: "timer", help: "Verblassende Tinte ein/aus",
                           selected: state.fadeEnabled) {
                    state.fadeEnabled.toggle()
                }
                Slider(value: Binding(get: { state.fadeDuration },
                                      set: { state.fadeDuration = ($0 * 2).rounded() / 2 }),
                       in: 1...10)
                    .controlSize(.small)
                    .frame(width: 70)
                    .disabled(!state.fadeEnabled)
                    .opacity(state.fadeEnabled ? 1 : 0.4)
                    .help("Dauer bis zum Verblassen")
                Text(String(format: "%.1f s", state.fadeDuration))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(state.fadeEnabled ? 0.85 : 0.4))
                    .frame(width: 36, alignment: .leading)
            }
        }
    }

    private func isSame(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return false }
        return abs(x.redComponent - y.redComponent) < 0.01
            && abs(x.greenComponent - y.greenComponent) < 0.01
            && abs(x.blueComponent - y.blueComponent) < 0.01
    }
}

struct ToolButton: View {
    let symbol: String
    let help: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 28)
                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.9))
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Color.white.opacity(0.92) : Color.white.opacity(0.001))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct Swatch: View {
    let color: NSColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(nsColor: color))
                .frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .padding(2)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
