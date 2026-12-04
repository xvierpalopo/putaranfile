import AppKit
import SwiftUI

/// A donut drawn from three strokes: the top face, its hole, and the lower rim of the body. One geometry for the menu bar icon (a template image)
/// and for the SwiftUI stand-ins, so they never drift apart. Vector: sharp at every scale.
enum DonutGlyph {
    /// Strokes to draw (round caps and joins) inside `r`: the top face, its big hole, and the rounded body under it. At 18 points that is all a
    /// donut needs; the icing and its drips (in the logo) would only turn into noise.
    static func paths(in r: CGRect) -> [CGPath] {
        let w = r.width, h = r.height
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + w * x, y: r.minY + h * y) }  // 0...1, y up
        let cx = 0.5, rx = 0.45, ry = 0.30, face = 0.60
        let top = CGPath(ellipseIn: CGRect(x: r.minX + w * (cx - rx), y: r.minY + h * (face - ry), width: w * rx * 2, height: h * ry * 2), transform: nil)
        let hole = CGPath(ellipseIn: CGRect(x: r.minX + w * (cx - 0.165), y: r.minY + h * (face - 0.105 + 0.01), width: w * 0.33, height: h * 0.21), transform: nil)
        let body = CGMutablePath()  // from the face's left edge round the underside to its right edge
        body.move(to: pt(cx - rx, face))
        body.addCurve(to: pt(cx + rx, face), control1: pt(cx - rx - 0.005, 0.0), control2: pt(cx + rx + 0.005, 0.0))
        return [top, hole, body]
    }

    /// The menu bar icon: a template image (black + alpha), so macOS tints it for light and dark bars and for the pressed state.
    static func menuBarImage(size: CGFloat = 18) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.black.setStroke()
            let lw = size * 0.082
            for p in paths(in: rect.insetBy(dx: size * 0.02, dy: size * 0.02)) {
                let b = NSBezierPath(cgPath: p); b.lineWidth = lw; b.lineCapStyle = .round; b.lineJoinStyle = .round; b.stroke()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "PutaranFile"
        return img
    }
}

struct DonutGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // SwiftUI's y axis points down, the glyph's up: flip it inside the rect
        for c in DonutGlyph.paths(in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height)) {
            p.addPath(Path(c), transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: rect.minX, ty: rect.maxY))
        }
        return p
    }
}
