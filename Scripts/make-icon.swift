// Renders the app icon variants: swift Scripts/make-icon.swift <output-dir>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let size = 1024.0

func render(_ name: String, background: [NSColor], glyph: NSColor, glow: NSColor?) {
    // App icons must be opaque, so draw into a context with no alpha channel.
    let context = CGContext(
        data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    NSGradient(colors: background)!.draw(in: rect, angle: -60)

    if let glow {
        let halo = NSGradient(colors: [glow.withAlphaComponent(0.55), glow.withAlphaComponent(0)])!
        halo.draw(fromCenter: NSPoint(x: size / 2, y: size / 2), radius: 0,
                  toCenter: NSPoint(x: size / 2, y: size / 2), radius: size * 0.42, options: [])
    }

    let config = NSImage.SymbolConfiguration(pointSize: 560, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [glyph]))
    if let symbol = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let s = symbol.size
        symbol.draw(in: NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name))
}

render("AppIcon.png",
       background: [NSColor(red: 0.20, green: 0.80, blue: 0.55, alpha: 1), NSColor(red: 0.05, green: 0.45, blue: 0.75, alpha: 1)],
       glyph: .white, glow: .white)
render("AppIcon-Dark.png",
       background: [NSColor(white: 0.12, alpha: 1), NSColor(white: 0.02, alpha: 1)],
       glyph: NSColor(red: 0.35, green: 0.95, blue: 0.6, alpha: 1), glow: NSColor(red: 0.2, green: 0.9, blue: 0.5, alpha: 1))
render("AppIcon-Tinted.png",
       background: [NSColor(white: 0.08, alpha: 1), NSColor.black],
       glyph: NSColor(white: 0.92, alpha: 1), glow: nil)
