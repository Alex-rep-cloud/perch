import AppKit

extension Feather {
    /// The feather for the menu bar: one color, so macOS turns it dark or light with the bar.
    static func menuIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            // The 80 x 80 drawing of Feather.draw, 17 points wide.
            let k: CGFloat = 17 / 70; c.translateBy(x: 9 - 39.5 * k, y: 9 - 39.5 * k); c.scaleBy(x: k, y: k); c.setLineCap(.round)
            let vane = CGMutablePath(), quill = CGMutablePath()
            vane.move(to: p(18, 60)); vane.addCurve(to: p(72, 6), control1: p(14, 36), control2: p(34, 10))
            vane.addCurve(to: p(58, 42), control1: p(74, 22), control2: p(68, 34)); vane.addLine(to: p(48, 39)); vane.addLine(to: p(53, 47))
            vane.addCurve(to: p(18, 60), control1: p(44, 56), control2: p(32, 61)); vane.closeSubpath()
            quill.move(to: p(8, 72)); quill.addCurve(to: p(62, 15), control1: p(22, 50), control2: p(40, 30))
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            c.setStrokeColor(.black); c.setFillColor(.black); c.addPath(quill); c.setLineWidth(5.5); c.strokePath()
            c.addPath(vane); c.fillPath()
            // The shaft is cut out of the vane.
            c.addPath(vane); c.clip(); c.setBlendMode(.clear); c.addPath(quill); c.setLineWidth(4.6); c.strokePath()
            c.endTransparencyLayer(); return true
        }
        image.isTemplate = true; image.accessibilityDescription = "Perch"; return image
    }
}
