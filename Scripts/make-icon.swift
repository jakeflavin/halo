// Draws the app icon (DESIGN.md: the warm ring on a near-black tile) into Halo/Resources/Assets.xcassets.
// Run from the repo root: swift Scripts/make-icon.swift
import AppKit

let out = "Halo/Resources/Assets.xcassets/AppIcon.appiconset"
let warm = NSColor(srgbRed: 1, green: 0.91, blue: 0.78, alpha: 1)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: an 824/1024 tile, centred, with a soft drop shadow.
    let tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 28 / 1024, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath)
    ctx.setFillColor(NSColor(srgbRed: 0.075, green: 0.07, blue: 0.065, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    // A faint warm wash from the ring.
    let colors = [warm.withAlphaComponent(0.16).cgColor, warm.withAlphaComponent(0).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
    let c = CGPoint(x: tile.midX, y: tile.midY)
    ctx.drawRadialGradient(grad, startCenter: c, startRadius: tile.width * 0.2, endCenter: c, endRadius: tile.width * 0.62, options: [])

    // The ring, with a glow.
    let r = tile.width * 0.29
    let ring = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
    let lw = max(1.2, tile.width * 0.075)
    ctx.setShadow(offset: .zero, blur: tile.width * 0.09, color: warm.withAlphaComponent(0.9).cgColor)
    ctx.setStrokeColor(warm.cgColor)
    ctx.setLineWidth(lw)
    ctx.strokeEllipse(in: ring)
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
    ctx.setLineWidth(lw * 0.3)
    ctx.strokeEllipse(in: ring)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try! render(pt * scale).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
        images.append("""
            { "idiom" : "mac", "scale" : "\(scale)x", "size" : "\(pt)x\(pt)", "filename" : "\(name)" }
        """)
    }
}
let contents = "{\n  \"images\" : [\n\(images.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try! contents.write(toFile: "\(out)/Contents.json", atomically: true, encoding: .utf8)
print("icon written")
