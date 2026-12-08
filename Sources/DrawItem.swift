import AppKit
import QuartzCore

enum ItemKind { case pen, highlighter, arrow, rect, text }

final class DrawItem {
    static let fadeOutTime: CFTimeInterval = 0.7

    let kind: ItemKind
    let color: NSColor
    let width: CGFloat
    var points: [CGPoint] = [] { didSet { cachedPath = nil } }
    var text = ""
    var fontSize: CGFloat = 20
    /// Moment when the fade-out starts (nil = permanent).
    var fadeStart: CFTimeInterval?

    private var cachedPath: CGPath?

    init(kind: ItemKind, color: NSColor, width: CGFloat) {
        self.kind = kind
        self.color = color
        self.width = width
    }

    var strokeWidth: CGFloat {
        kind == .highlighter ? max(10, width * 3) : width
    }

    var isMeaningful: Bool {
        switch kind {
        case .pen, .highlighter: return !points.isEmpty
        case .arrow:
            guard points.count == 2 else { return false }
            return hypot(points[1].x - points[0].x, points[1].y - points[0].y) >= 4
        case .rect:
            let r = rect
            return r.width >= 3 || r.height >= 3
        case .text:
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func alpha(at now: CFTimeInterval) -> CGFloat {
        guard let fs = fadeStart, now > fs else { return 1 }
        return max(0, 1 - CGFloat((now - fs) / Self.fadeOutTime))
    }

    var rect: CGRect {
        guard points.count == 2 else { return .zero }
        return CGRect(x: min(points[0].x, points[1].x), y: min(points[0].y, points[1].y),
                      width: abs(points[1].x - points[0].x), height: abs(points[1].y - points[0].y))
    }

    // MARK: Text

    var textAttributes: [NSAttributedString.Key: Any] {
        Self.textAttributes(fontSize: fontSize, color: color)
    }

    static func textAttributes(fontSize: CGFloat, color: NSColor) -> [NSAttributedString.Key: Any] {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = .zero
        return [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: color,
            .shadow: shadow,
        ]
    }

    var textBounds: CGRect {
        guard let o = points.first else { return .zero }
        let size = (text as NSString).size(withAttributes: textAttributes)
        return CGRect(origin: o, size: size)
    }

    // MARK: Geometry

    var path: CGPath {
        if let c = cachedPath { return c }
        let p = CGMutablePath()
        switch kind {
        case .pen, .highlighter:
            guard let first = points.first else { break }
            p.move(to: first)
            if points.count == 1 {
                p.addLine(to: first)
            } else if points.count == 2 {
                p.addLine(to: points[1])
            } else {
                for i in 1..<(points.count - 1) {
                    let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2,
                                      y: (points[i].y + points[i + 1].y) / 2)
                    p.addQuadCurve(to: mid, control: points[i])
                }
                p.addLine(to: points[points.count - 1])
            }
        case .arrow:
            if points.count == 2 {
                p.move(to: points[0])
                p.addLine(to: points[1])
            }
        case .rect:
            p.addRect(rect)
        case .text:
            p.addRect(textBounds)
        }
        cachedPath = p
        return p
    }

    func hit(_ pt: CGPoint, radius: CGFloat) -> Bool {
        switch kind {
        case .pen, .highlighter, .arrow:
            let outline = path.copy(strokingWithWidth: strokeWidth + radius * 2,
                                    lineCap: .round, lineJoin: .round, miterLimit: 1)
            return outline.contains(pt)
        case .rect:
            return rect.insetBy(dx: -(radius + width / 2), dy: -(radius + width / 2)).contains(pt)
        case .text:
            return textBounds.insetBy(dx: -radius, dy: -radius).contains(pt)
        }
    }

    // MARK: Drawing

    func draw(in ctx: CGContext) {
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch kind {
        case .pen:
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(strokeWidth)
            ctx.addPath(path)
            ctx.strokePath()

        case .highlighter:
            ctx.setStrokeColor(color.withAlphaComponent(0.38).cgColor)
            ctx.setLineWidth(strokeWidth)
            ctx.setLineCap(.butt)
            ctx.addPath(path)
            ctx.strokePath()

        case .arrow:
            drawArrow(in: ctx)

        case .rect:
            let r = rect
            ctx.setFillColor(color.withAlphaComponent(0.15).cgColor)
            ctx.fill(r)
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.stroke(r)

        case .text:
            guard let o = points.first else { return }
            NSGraphicsContext.saveGraphicsState()
            (text as NSString).draw(at: o, withAttributes: textAttributes)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func drawArrow(in ctx: CGContext) {
        guard points.count == 2 else { return }
        let a = points[0], b = points[1]
        let dx = b.x - a.x, dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0.5 else { return }
        let ang = atan2(dy, dx)
        let head = min(max(18, width * 4.5), len)
        let spread: CGFloat = .pi / 7
        let left = CGPoint(x: b.x - head * cos(ang - spread), y: b.y - head * sin(ang - spread))
        let right = CGPoint(x: b.x - head * cos(ang + spread), y: b.y - head * sin(ang + spread))
        let shaftEnd = CGPoint(x: b.x - head * 0.7 * cos(ang), y: b.y - head * 0.7 * sin(ang))

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.move(to: a)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(min(width, 4))
        ctx.move(to: b)
        ctx.addLine(to: left)
        ctx.addLine(to: right)
        ctx.closePath()
        ctx.drawPath(using: .fillStroke)
    }
}
