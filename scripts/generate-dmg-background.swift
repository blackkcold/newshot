import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: generate-dmg-background.swift OUTPUT.png\n".utf8))
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let pointSize = NSSize(width: 800, height: 500)
let scale = 2

guard
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(pointSize.width) * scale,
        pixelsHigh: Int(pointSize.height) * scale,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
else {
    FileHandle.standardError.write(Data("Unable to create DMG background bitmap.\n".utf8))
    exit(1)
}

bitmap.size = pointSize
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

// Orbit palette: deep night base, indigo glow, lavender accents.
let orbitIndigo = NSColor(srgbRed: 81.0 / 255.0, green: 69.0 / 255.0, blue: 174.0 / 255.0, alpha: 1)
let orbitLavender = NSColor(srgbRed: 170.0 / 255.0, green: 160.0 / 255.0, blue: 255.0 / 255.0, alpha: 1)

let bounds = NSRect(origin: .zero, size: pointSize)
let nightColors = [
    NSColor(srgbRed: 8.0 / 255.0, green: 8.0 / 255.0, blue: 10.0 / 255.0, alpha: 1),
    NSColor(srgbRed: 20.0 / 255.0, green: 17.0 / 255.0, blue: 40.0 / 255.0, alpha: 1),
    NSColor(srgbRed: 30.0 / 255.0, green: 24.0 / 255.0, blue: 64.0 / 255.0, alpha: 1),
]
NSGradient(colors: nightColors)?.draw(in: bounds, angle: 18)

// Soft header glow stays above y = 310, clear of the Finder icon band.
let glowCenter = NSPoint(x: 400, y: 520)
let glowStart = NSColor(srgbRed: 114.0 / 255.0, green: 99.0 / 255.0, blue: 205.0 / 255.0, alpha: 0.30)
if let glow = NSGradient(
    colorsAndLocations: (glowStart, 0.0),
    (orbitIndigo.withAlphaComponent(0.12), 0.55),
    (orbitIndigo.withAlphaComponent(0.0), 1.0)
) {
    glow.draw(fromCenter: glowCenter, radius: 0, toCenter: glowCenter, radius: 210, options: [])
}

private struct OrbitRing {
    let width: CGFloat
    let height: CGFloat
    let alpha: CGFloat
}

// Concentric orbit arcs sit in the header only; they never reach the icon band.
let orbitCenter = NSPoint(x: 400, y: 500)
private let orbits: [OrbitRing] = [
    OrbitRing(width: 720, height: 260, alpha: 0.05),
    OrbitRing(width: 600, height: 210, alpha: 0.07),
    OrbitRing(width: 480, height: 160, alpha: 0.09),
]
for orbit in orbits {
    let rect = NSRect(
        x: orbitCenter.x - orbit.width / 2,
        y: orbitCenter.y - orbit.height / 2,
        width: orbit.width,
        height: orbit.height
    )
    orbitLavender.withAlphaComponent(orbit.alpha).setStroke()
    let path = NSBezierPath(ovalIn: rect)
    path.lineWidth = 1
    path.stroke()
}

// Viewfinder corner brackets echo the Orbit mark around the title block.
let titleFrame = NSRect(x: 148, y: 366, width: 504, height: 104)
let bracketLength: CGFloat = 16
let brackets = NSBezierPath()
brackets.lineWidth = 1.5
brackets.lineCapStyle = .round
brackets.lineJoinStyle = .round

brackets.move(to: NSPoint(x: titleFrame.minX, y: titleFrame.maxY - bracketLength))
brackets.line(to: NSPoint(x: titleFrame.minX, y: titleFrame.maxY))
brackets.line(to: NSPoint(x: titleFrame.minX + bracketLength, y: titleFrame.maxY))

brackets.move(to: NSPoint(x: titleFrame.maxX - bracketLength, y: titleFrame.maxY))
brackets.line(to: NSPoint(x: titleFrame.maxX, y: titleFrame.maxY))
brackets.line(to: NSPoint(x: titleFrame.maxX, y: titleFrame.maxY - bracketLength))

brackets.move(to: NSPoint(x: titleFrame.maxX, y: titleFrame.minY + bracketLength))
brackets.line(to: NSPoint(x: titleFrame.maxX, y: titleFrame.minY))
brackets.line(to: NSPoint(x: titleFrame.maxX - bracketLength, y: titleFrame.minY))

brackets.move(to: NSPoint(x: titleFrame.minX + bracketLength, y: titleFrame.minY))
brackets.line(to: NSPoint(x: titleFrame.minX, y: titleFrame.minY))
brackets.line(to: NSPoint(x: titleFrame.minX, y: titleFrame.minY + bracketLength))

orbitLavender.withAlphaComponent(0.18).setStroke()
brackets.stroke()

let centered = NSMutableParagraphStyle()
centered.alignment = .center

let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 38, weight: .bold),
    .foregroundColor: NSColor.white,
    .paragraphStyle: centered,
]
NSString(string: "SnapGlass").draw(
    in: NSRect(x: 160, y: 408, width: 480, height: 52),
    withAttributes: titleAttributes
)

let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 16, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.72),
    .paragraphStyle: centered,
]
NSString(string: "Capture clearly. Install simply.").draw(
    in: NSRect(x: 160, y: 376, width: 480, height: 28),
    withAttributes: subtitleAttributes
)

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 310, y: 245))
arrow.line(to: NSPoint(x: 490, y: 245))
arrow.move(to: NSPoint(x: 468, y: 263))
arrow.line(to: NSPoint(x: 490, y: 245))
arrow.line(to: NSPoint(x: 468, y: 227))
arrow.lineWidth = 5
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
NSColor(srgbRed: 201.0 / 255.0, green: 196.0 / 255.0, blue: 255.0 / 255.0, alpha: 0.90).setStroke()
arrow.stroke()

let hintAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.78),
    .paragraphStyle: centered,
]
NSString(string: "Drag SnapGlass to Applications").draw(
    in: NSRect(x: 240, y: 116, width: 320, height: 28),
    withAttributes: hintAttributes
)

NSGraphicsContext.restoreGraphicsState()

guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("Unable to encode DMG background PNG.\n".utf8))
    exit(1)
}

try pngData.write(to: outputURL, options: .atomic)
