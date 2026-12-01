// Draws the Pointsman app icon: a railway switch (turnout) on a night-to-teal tile with a signal lamp.
// Usage: swift scripts/make-icon.swift <out-1024.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824pt tile centred in 1024 with ~185pt corner radius.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(tilePath); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()

// Background gradient: night blue (top) to teal (bottom)
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(srgbRed: 0.07, green: 0.11, blue: 0.24, alpha: 1).cgColor,
    NSColor(srgbRed: 0.05, green: 0.36, blue: 0.42, alpha: 1).cgColor,
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// Soft top highlight
let hl = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor.white.withAlphaComponent(0.16).cgColor, NSColor.white.withAlphaComponent(0).cgColor,
] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(hl, startCenter: CGPoint(x: 380, y: 880), startRadius: 0, endCenter: CGPoint(x: 380, y: 880), endRadius: 520, options: [])

// Track geometry. Each track is a centreline; its two rails are the edges of that line stroked at the gauge,
// so the rails stay parallel through the curve. Tracks run off the tile edge (clipped), so no end caps show.
let gauge: CGFloat = 132
let cx: CGFloat = 470
let main = CGMutablePath()
main.move(to: CGPoint(x: cx, y: -50)); main.addLine(to: CGPoint(x: cx, y: 1100))
let branch = CGMutablePath()
branch.move(to: CGPoint(x: cx, y: -50))
branch.addLine(to: CGPoint(x: cx, y: 360))
branch.addCurve(to: CGPoint(x: 1120, y: 1060), control1: CGPoint(x: cx, y: 620), control2: CGPoint(x: 760, y: 820))
func rails(_ centre: CGPath) -> CGPath {
    centre.copy(strokingWithWidth: gauge, lineCap: .butt, lineJoin: .round, miterLimit: 10)
}

// Sleepers (ties) under the shared straight section
ctx.setFillColor(NSColor.white.withAlphaComponent(0.20).cgColor)
for i in 0..<6 {
    let y = 120 + CGFloat(i) * 58
    ctx.fill(CGRect(x: cx - gauge / 2 - 52, y: y, width: gauge + 104, height: 20))
}

ctx.setLineCap(.round)
ctx.setLineWidth(30)
// Main line dimmed: the switch is thrown to the branch.
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
ctx.addPath(rails(main)); ctx.strokePath()
// Branch bright, with a cool glow.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 26, color: NSColor(srgbRed: 0.55, green: 0.95, blue: 1, alpha: 0.6).cgColor)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.addPath(rails(branch)); ctx.strokePath()
ctx.restoreGState()

// Signal lamp: amber dot on a short mast, top-left
let lamp = CGPoint(x: 250, y: 735)
ctx.setFillColor(NSColor.white.withAlphaComponent(0.35).cgColor)
ctx.fill(CGRect(x: lamp.x - 7, y: 430, width: 14, height: lamp.y - 430))
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: NSColor(srgbRed: 1, green: 0.72, blue: 0.2, alpha: 0.9).cgColor)
ctx.setFillColor(NSColor(srgbRed: 1, green: 0.74, blue: 0.24, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: lamp.x - 44, y: lamp.y - 44, width: 88, height: 88))
ctx.restoreGState()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
