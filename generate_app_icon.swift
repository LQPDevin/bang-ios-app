import AppKit
import Foundation

let destinationDirectory = URL(
    fileURLWithPath: "/Users/liuqingping/Desktop/codex_project/anytime_record_app/AnytimeRecordStyled/Resources/Assets.xcassets/AppIcon.appiconset",
    isDirectory: true
)

let iconSpecs: [(name: String, size: CGFloat)] = [
    ("Icon-20@2x.png", 40),
    ("Icon-20@3x.png", 60),
    ("Icon-29@2x.png", 58),
    ("Icon-29@3x.png", 87),
    ("Icon-40@2x.png", 80),
    ("Icon-40@3x.png", 120),
    ("Icon-60@2x.png", 120),
    ("Icon-60@3x.png", 180),
    ("AppIcon-1024.png", 1024)
]

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func ovalPath(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: CGRect(x: x, y: y, width: width, height: height))
}

func capsulePath(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSBezierPath {
    roundedRectPath(CGRect(x: x, y: y, width: width, height: height), radius: height / 2)
}

func drawGradient(in rect: CGRect, colors: [NSColor], angle: CGFloat) {
    let gradient = NSGradient(colors: colors)!
    gradient.draw(in: rect, angle: angle)
}

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))

    image.lockFocus()

    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    NSColor.clear.setFill()
    rect.fill()

    let backgroundPath = roundedRectPath(rect.insetBy(dx: size * 0.012, dy: size * 0.012), radius: size * 0.235)
    backgroundPath.addClip()

    drawGradient(
        in: rect,
        colors: [
            NSColor(calibratedRed: 0.70, green: 0.89, blue: 1.00, alpha: 1),
            NSColor(calibratedRed: 0.56, green: 0.82, blue: 0.99, alpha: 1),
            NSColor(calibratedRed: 0.45, green: 0.76, blue: 0.97, alpha: 1)
        ],
        angle: -28
    )

    let glow = NSBezierPath(ovalIn: CGRect(x: size * 0.17, y: size * 0.15, width: size * 0.70, height: size * 0.70))
    NSColor.white.withAlphaComponent(0.12).setFill()
    glow.fill()

    let earShadow = NSShadow()
    earShadow.shadowBlurRadius = size * 0.03
    earShadow.shadowOffset = CGSize(width: 0, height: -size * 0.006)
    earShadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
    earShadow.set()

    NSColor.white.setFill()
    roundedRectPath(CGRect(x: size * 0.23, y: size * 0.58, width: size * 0.16, height: size * 0.34), radius: size * 0.09).fill()
    roundedRectPath(CGRect(x: size * 0.61, y: size * 0.58, width: size * 0.16, height: size * 0.34), radius: size * 0.09).fill()

    NSGraphicsContext.current?.saveGraphicsState()
    NSColor(calibratedRed: 1.00, green: 0.79, blue: 0.84, alpha: 0.96).setFill()
    roundedRectPath(CGRect(x: size * 0.27, y: size * 0.63, width: size * 0.08, height: size * 0.22), radius: size * 0.045).fill()
    roundedRectPath(CGRect(x: size * 0.65, y: size * 0.63, width: size * 0.08, height: size * 0.22), radius: size * 0.045).fill()
    NSGraphicsContext.current?.restoreGraphicsState()

    NSGraphicsContext.current?.saveGraphicsState()
    let headShadow = NSShadow()
    headShadow.shadowBlurRadius = size * 0.045
    headShadow.shadowOffset = CGSize(width: 0, height: -size * 0.012)
    headShadow.shadowColor = NSColor.black.withAlphaComponent(0.10)
    headShadow.set()

    let head = ovalPath(x: size * 0.24, y: size * 0.27, width: size * 0.52, height: size * 0.46)
    NSColor.white.setFill()
    head.fill()
    NSGraphicsContext.current?.restoreGraphicsState()

    let body = capsulePath(x: size * 0.27, y: size * 0.06, width: size * 0.46, height: size * 0.25)
    NSColor.white.setFill()
    body.fill()

    let neck = capsulePath(x: size * 0.30, y: size * 0.22, width: size * 0.40, height: size * 0.05)
    drawGradient(
        in: neck.bounds,
        colors: [
            NSColor(calibratedRed: 0.84, green: 0.91, blue: 0.97, alpha: 1),
            NSColor(calibratedRed: 0.76, green: 0.85, blue: 0.94, alpha: 1)
        ],
        angle: 0
    )
    neck.addClip()
    neck.fill()

    let leftEye = ovalPath(x: size * 0.37, y: size * 0.38, width: size * 0.09, height: size * 0.10)
    NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.24, alpha: 1).setFill()
    leftEye.fill()

    let rightEye = ovalPath(x: size * 0.54, y: size * 0.38, width: size * 0.09, height: size * 0.10)
    rightEye.fill()

    NSColor.white.setFill()
    ovalPath(x: size * 0.385, y: size * 0.435, width: size * 0.022, height: size * 0.022).fill()
    ovalPath(x: size * 0.555, y: size * 0.435, width: size * 0.022, height: size * 0.022).fill()

    let nose = capsulePath(x: size * 0.47, y: size * 0.33, width: size * 0.06, height: size * 0.035)
    NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.76, alpha: 1).setFill()
    nose.fill()

    let sheen = NSBezierPath()
    sheen.move(to: CGPoint(x: size * 0.18, y: size * 0.90))
    sheen.curve(
        to: CGPoint(x: size * 0.50, y: size * 0.98),
        controlPoint1: CGPoint(x: size * 0.24, y: size * 0.98),
        controlPoint2: CGPoint(x: size * 0.40, y: size * 1.00)
    )
    sheen.curve(
        to: CGPoint(x: size * 0.74, y: size * 0.84),
        controlPoint1: CGPoint(x: size * 0.62, y: size * 0.95),
        controlPoint2: CGPoint(x: size * 0.72, y: size * 0.90)
    )
    sheen.line(to: CGPoint(x: size * 0.74, y: size * 0.98))
    sheen.line(to: CGPoint(x: size * 0.18, y: size * 0.98))
    sheen.close()
    NSColor.white.withAlphaComponent(0.10).setFill()
    sheen.fill()

    image.unlockFocus()
    return image
}

func pngData(from image: NSImage, size: CGFloat) -> Data {
    let targetRect = CGRect(x: 0, y: 0, width: size, height: size)
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    bitmap.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: targetRect)
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Unable to create PNG data")
    }

    return data
}

for spec in iconSpecs {
    let image = drawIcon(size: spec.size)
    let outputURL = destinationDirectory.appendingPathComponent(spec.name)
    try pngData(from: image, size: spec.size).write(to: outputURL, options: .atomic)
    print("wrote \(outputURL.path)")
}
