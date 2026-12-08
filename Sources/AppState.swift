import AppKit
import Combine

enum Tool: String, CaseIterable {
    case cursor, pen, highlighter, arrow, rect, text, eraser

    var symbol: String {
        switch self {
        case .cursor: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .text: return "textformat"
        case .eraser: return "eraser"
        }
    }

    var title: String {
        switch self {
        case .cursor: return "Maus (Klicks durchreichen) – ⌥⇧A"
        case .pen: return "Stift"
        case .highlighter: return "Textmarker"
        case .arrow: return "Pfeil (⇧ = 45°-Raster)"
        case .rect: return "Rechteck (⇧ = Quadrat)"
        case .text: return "Text (Enter = fertig, ⇧Enter = neue Zeile)"
        case .eraser: return "Radierer"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    static let defaultColor = NSColor(srgbRed: 0.0, green: 0.9, blue: 1.0, alpha: 1)

    static let palette: [NSColor] = [
        defaultColor,                                                    // Cyan
        NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1),        // Rot
        NSColor(srgbRed: 1.0, green: 0.84, blue: 0.0, alpha: 1),         // Gelb
        NSColor(srgbRed: 0.2, green: 0.85, blue: 0.3, alpha: 1),         // Grün
        NSColor(srgbRed: 1.0, green: 0.25, blue: 0.8, alpha: 1),         // Magenta
        NSColor(srgbRed: 1.0, green: 0.58, blue: 0.0, alpha: 1),         // Orange
        NSColor.white,
        NSColor.black,
    ]

    private let defaults = UserDefaults.standard

    /// Start in cursor mode so launching the app never blocks the screen.
    @Published var tool: Tool = .cursor {
        didSet {
            if tool != .cursor {
                lastDrawTool = tool
                if !drawingsVisible { drawingsVisible = true }
            }
        }
    }
    private(set) var lastDrawTool: Tool = .pen

    @Published var color: NSColor {
        didSet { defaults.set(Self.encode(color), forKey: "color") }
    }
    @Published var width: Double {
        didSet { defaults.set(width, forKey: "width") }
    }
    @Published var fadeEnabled: Bool {
        didSet { defaults.set(fadeEnabled, forKey: "fadeEnabled") }
    }
    @Published var fadeDuration: Double {
        didSet { defaults.set(fadeDuration, forKey: "fadeDuration") }
    }
    @Published var drawingsVisible = true
    @Published var toolbarCollapsed = false

    var fontSize: CGFloat { CGFloat(12 + width * 2) }
    var eraserRadius: CGFloat { max(8, CGFloat(width) * 2) }

    private init() {
        color = Self.decode(defaults.string(forKey: "color")) ?? Self.defaultColor
        let w = defaults.double(forKey: "width")
        width = w > 0 ? w : 4
        fadeEnabled = defaults.bool(forKey: "fadeEnabled")
        let d = defaults.double(forKey: "fadeDuration")
        fadeDuration = d > 0 ? d : 3
    }

    func toggleCursorMode() {
        tool = (tool == .cursor) ? lastDrawTool : .cursor
    }

    private static func encode(_ c: NSColor) -> String {
        let s = c.usingColorSpace(.sRGB) ?? defaultColor
        return "\(s.redComponent),\(s.greenComponent),\(s.blueComponent)"
    }

    private static func decode(_ str: String?) -> NSColor? {
        guard let parts = str?.split(separator: ",").compactMap({ Double($0) }), parts.count == 3 else { return nil }
        return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    }
}
