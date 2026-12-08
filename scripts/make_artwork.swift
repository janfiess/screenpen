// Renders the app icon (1024 px) and the DMG background.
// Usage: swift make_artwork.swift <icon.png> <dmg-background.png> <dmg-background@2x.png>
import AppKit

func png(_ size: NSSize, scale: CGFloat = 1, to path: String, draw: (CGContext, NSSize) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    draw(ctx.cgContext, size)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let cyan = NSColor(srgbRed: 0, green: 0.9, blue: 1, alpha: 1)
let args = CommandLine.arguments

// MARK: Icon
png(NSSize(width: 1024, height: 1024), to: args[1]) { ctx, s in
    let inset: CGFloat = 100
    let r = CGRect(x: inset, y: inset, width: s.width - inset * 2, height: s.height - inset * 2)
    let bg = NSBezierPath(roundedRect: r, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.12, blue: 0.20, alpha: 1),
                        NSColor(srgbRed: 0.03, green: 0.04, blue: 0.08, alpha: 1)])!.draw(in: bg, angle: -90)
    ctx.restoreGState()

    // fake code lines
    NSColor.white.withAlphaComponent(0.13).setFill()
    let lines: [(CGFloat, CGFloat, CGFloat)] = [(200, 700, 300), (240, 640, 380), (240, 580, 260), (200, 520, 340), (240, 460, 420), (200, 400, 220)]
    for (x, y, w) in lines {
        NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: 26), xRadius: 13, yRadius: 13).fill()
    }

    // cyan rectangle highlight
    ctx.setStrokeColor(cyan.cgColor)
    ctx.setFillColor(cyan.withAlphaComponent(0.15).cgColor)
    ctx.setLineWidth(16)
    ctx.setLineJoin(.round)
    let box = CGRect(x: 215, y: 560, width: 300, height: 140)
    ctx.fill(box); ctx.stroke(box)

    // cyan arrow
    ctx.setLineCap(.round)
    ctx.setLineWidth(22)
    ctx.move(to: CGPoint(x: 560, y: 630))
    ctx.addCurve(to: CGPoint(x: 700, y: 390), control1: CGPoint(x: 760, y: 640), control2: CGPoint(x: 800, y: 470))
    ctx.strokePath()
    ctx.setFillColor(cyan.cgColor)
    ctx.move(to: CGPoint(x: 640, y: 350))
    ctx.addLine(to: CGPoint(x: 760, y: 360))
    ctx.addLine(to: CGPoint(x: 690, y: 450))
    ctx.closePath(); ctx.fillPath()

    // squiggle underline
    ctx.setLineWidth(18)
    ctx.move(to: CGPoint(x: 220, y: 330))
    for i in 0..<6 {
        let x = 220 + CGFloat(i) * 70
        ctx.addQuadCurve(to: CGPoint(x: x + 70, y: 330), control: CGPoint(x: x + 35, y: i % 2 == 0 ? 290 : 370))
    }
    ctx.strokePath()
}

// MARK: DMG background
func dmgBackground(_ ctx: CGContext, _ s: NSSize) {
    NSGradient(colors: [NSColor(srgbRed: 0.97, green: 0.98, blue: 0.99, alpha: 1),
                        NSColor(srgbRed: 0.90, green: 0.93, blue: 0.96, alpha: 1)])!
        .draw(in: CGRect(origin: .zero, size: s), angle: -90)
    // arrow from app (x≈165) to Applications (x≈495), icons at y≈200 (Finder coords from top) -> 200 from bottom in 400 high
    let y: CGFloat = s.height - 195
    ctx.setStrokeColor(NSColor(srgbRed: 0, green: 0.7, blue: 0.85, alpha: 1).cgColor)
    ctx.setLineWidth(6); ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 265, y: y)); ctx.addLine(to: CGPoint(x: 380, y: y)); ctx.strokePath()
    ctx.setFillColor(NSColor(srgbRed: 0, green: 0.7, blue: 0.85, alpha: 1).cgColor)
    ctx.move(to: CGPoint(x: 400, y: y)); ctx.addLine(to: CGPoint(x: 375, y: y + 16)); ctx.addLine(to: CGPoint(x: 375, y: y - 16))
    ctx.closePath(); ctx.fillPath()

    let para = NSMutableParagraphStyle(); para.alignment = .center
    let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 20, weight: .semibold),
                                                .foregroundColor: NSColor(white: 0.15, alpha: 1), .paragraphStyle: para]
    let sub: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13),
                                              .foregroundColor: NSColor(white: 0.4, alpha: 1), .paragraphStyle: para]
    ("Screenpen installieren" as NSString).draw(in: CGRect(x: 0, y: s.height - 60, width: s.width, height: 30), withAttributes: title)
    ("Ziehe Screenpen in den Programme-Ordner" as NSString)
        .draw(in: CGRect(x: 0, y: 50, width: s.width, height: 20), withAttributes: sub)
}
png(NSSize(width: 660, height: 400), to: args[2], draw: dmgBackground)
png(NSSize(width: 660, height: 400), scale: 2, to: args[3], draw: dmgBackground)
