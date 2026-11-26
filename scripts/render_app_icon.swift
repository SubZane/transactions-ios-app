// Renders the app icons into the asset catalog: swiftc -O -o /tmp/icon scripts/render_app_icon.swift && /tmp/icon Transactions/Transactions/Assets.xcassets
import AppKit
import CoreText

// Renders the app icon: the brand gradient (docs/DESIGN.md) with a white scale. Staging gets an orange band.
func render(staging: Bool, to path: String) {
    let size = 1024
    // Opaque RGB without alpha, as the App Store wants. AppKit draws into it through a wrapping NSGraphicsContext.
    let cg = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let graphics = NSGraphicsContext(cgContext: cg, flipped: false)
    NSGraphicsContext.current = graphics
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let top = NSColor(srgbRed: 0x1F / 255, green: 0x9D / 255, blue: 0x5C / 255, alpha: 1)
    let bottom = NSColor(srgbRed: 0x14 / 255, green: 0x46 / 255, blue: 0x2B / 255, alpha: 1)
    NSGradient(starting: bottom, ending: top)!.draw(in: rect, angle: 90)

    let config = NSImage.SymbolConfiguration(pointSize: 520, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    let symbol = NSImage(systemSymbolName: "scalemass.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    let symbolSize = symbol.size
    let origin = NSPoint(x: (CGFloat(size) - symbolSize.width) / 2, y: (CGFloat(size) - symbolSize.height) / 2 + (staging ? 60 : 10))
    symbol.draw(in: NSRect(origin: origin, size: symbolSize))

    if staging {
        let band = NSRect(x: 0, y: 70, width: size, height: 170)
        graphics.cgContext.setFillColor(CGColor(srgbRed: 0xF4 / 255, green: 0x72 / 255, blue: 0x30 / 255, alpha: 1))
        graphics.cgContext.fill(band)
        // Core Text straight into the bitmap context: AppKit's text drawing needs a running app.
        let font = CTFontCreateUIFontForLanguage(.system, 112, nil)!
        let heavy = CTFontCreateCopyWithSymbolicTraits(font, 112, nil, .traitBold, .traitBold) ?? font
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): heavy,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1),
            NSAttributedString.Key(kCTKernAttributeName as String): 8,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "STAGING", attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let context = graphics.cgContext
        context.textPosition = CGPoint(x: (CGFloat(size) - bounds.width) / 2 - bounds.minX, y: band.midY - bounds.height / 2 - bounds.minY)
        CTLineDraw(line, context)
    }
    graphics.flushGraphics()
    NSGraphicsContext.current = nil
    let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let assets = CommandLine.arguments[1]
render(staging: false, to: "\(assets)/AppIcon.appiconset/AppIcon.png")
render(staging: true, to: "\(assets)/AppIconStaging.appiconset/AppIcon.png")
print("ok")
