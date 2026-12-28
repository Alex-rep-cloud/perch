// Draws Perch's app icon, the same feather as on screen, and writes Perch.icns. Run: swift icon.swift
import AppKit

func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func picture(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let u = CGFloat(px) / 1024; c.scaleBy(x: u, y: u)
    // The tile: Apple's grid, 824 of 1024.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 20 * u, color: rgb(0, 0.3)); c.addPath(tile); c.setFillColor(rgb(0x2a1620)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(tile); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [rgb(0x4d2a3b), rgb(0x23111a)] as CFArray, locations: nil)!, start: p(512, 924), end: p(512, 100), options: [])
    c.restoreGState()
    // The feather, drawn on an 80 point square with y down, as in Feather.swift.
    let k: CGFloat = 8.4
    c.translateBy(x: 512 - 39.5 * k, y: 512 + 39.5 * k); c.scaleBy(x: k, y: -k); c.setLineCap(.round); c.setLineJoin(.round)
    func vane(_ a: CGPoint, _ b: CGPoint) -> CGPath {
        let v = CGMutablePath(); v.move(to: p(18, 60)); v.addCurve(to: p(72, 6), control1: a, control2: b)
        v.addCurve(to: p(58, 42), control1: p(74, 22), control2: p(68, 34)); v.addLine(to: p(50, 41)); v.addLine(to: p(54, 46))
        v.addCurve(to: p(18, 60), control1: p(44, 56), control2: p(32, 61)); v.closeSubpath(); return v
    }
    let pale = vane(p(14, 36), p(34, 10)), dark = vane(p(30, 40), p(46, 24)), quill = CGMutablePath()
    quill.move(to: p(7, 73)); quill.addCurve(to: p(68, 10), control1: p(22, 50), control2: p(42, 28))
    func line(_ w: CGFloat, _ h: Int) { c.addPath(quill); c.setLineWidth(w); c.setStrokeColor(rgb(h)); c.strokePath() }
    c.setShadow(offset: CGSize(width: 0, height: -12 * u), blur: 26 * u, color: rgb(0, 0.45)); c.beginTransparencyLayer(auxiliaryInfo: nil)
    line(4.6, 0xfff4d6)
    c.addPath(pale); c.setFillColor(rgb(0xfff4d6)); c.fillPath(); c.addPath(dark); c.setFillColor(rgb(0xe2b866)); c.fillPath()
    c.addPath(pale); c.clip(); line(2.4, 0x5b2a3c)
    c.endTransparencyLayer()
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appending(path: "Perch-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
// Only large sizes: macOS puts hand-drawn small ones inside a second tile, but scales these down cleanly.
for s in [128, 256, 512] {
    try picture(s).write(to: set.appending(path: "icon_\(s)x\(s).png")); try picture(s * 2).write(to: set.appending(path: "icon_\(s)x\(s)@2x.png"))
}
let t = Process(); t.executableURL = URL(filePath: "/usr/bin/iconutil"); t.arguments = ["-c", "icns", set.path, "-o", "Perch.icns"]
try t.run(); t.waitUntilExit(); try FileManager.default.removeItem(at: set); exit(t.terminationStatus)
