#!/usr/bin/env swift
// Generates the site Open Graph card and the GitHub social preview from the
// approved Orbit app icon. No third-party dependencies, no network access.
//
// Usage: swift scripts/generate-social-images.swift

import AppKit
import Foundation

private struct Output {
    let path: String
    let width: Int
    let height: Int
}

private let outputs = [
    Output(path: "site/assets/og.png", width: 1200, height: 630),
    Output(path: "Docs/images/social-preview.png", width: 1280, height: 640),
]

private let designWidth: CGFloat = 1200
private let designHeight: CGFloat = 630

private func srgb(_ hex: String, alpha: CGFloat = 1) -> NSColor {
    let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    guard let value = UInt32(digits, radix: 16) else {
        return NSColor.black
    }
    let red = CGFloat((value >> 16) & 0xFF) / 255
    let green = CGFloat((value >> 8) & 0xFF) / 255
    let blue = CGFloat(value & 0xFF) / 255
    return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

private func roundedRect(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

private struct TextLine {
    let text: String
    let font: NSFont
    let color: NSColor
    let originX: CGFloat
    let top: CGFloat
    let width: CGFloat
    var lineHeight: CGFloat?
    var tracking: CGFloat = 0
    let canvasHeight: CGFloat
}

private func drawText(_ line: TextLine) -> CGFloat {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byWordWrapping
    if let lineHeight = line.lineHeight {
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
    }

    var attributes: [NSAttributedString.Key: Any] = [
        .font: line.font,
        .foregroundColor: line.color,
        .paragraphStyle: paragraph,
    ]
    if line.tracking != 0 {
        attributes[.kern] = line.tracking
    }

    let attributed = NSAttributedString(string: line.text, attributes: attributes)
    let measured = attributed.boundingRect(
        with: NSSize(width: line.width, height: 1000),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    let height = ceil(measured.height)
    let rect = NSRect(
        x: line.originX,
        y: line.canvasHeight - line.top - height,
        width: line.width,
        height: height
    )
    attributed.draw(
        with: rect,
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    return line.top + height
}

private func drawRadialGlow(
    center: NSPoint,
    radius: CGFloat,
    color: NSColor,
    canvasHeight: CGFloat
) {
    let rect = NSRect(
        x: center.x - radius,
        y: canvasHeight - center.y - radius,
        width: radius * 2,
        height: radius * 2
    )
    guard let gradient = NSGradient(starting: color, ending: color.withAlphaComponent(0)) else {
        return
    }
    gradient.draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
}

private func drawCard(icon: NSImage, canvasWidth: CGFloat, canvasHeight: CGFloat) {
    drawBackground(canvasWidth: canvasWidth, canvasHeight: canvasHeight)
    drawBrandLockup(icon: icon, canvasHeight: canvasHeight)
    drawHeadline(canvasHeight: canvasHeight)
    drawDomainCapsule(canvasHeight: canvasHeight)
    drawProductNote(canvasHeight: canvasHeight)
    drawOrbitIcon(icon: icon, canvasHeight: canvasHeight)
    drawActionBar(canvasHeight: canvasHeight)
}

private func drawBackground(canvasWidth: CGFloat, canvasHeight: CGFloat) {
    let background = NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
    srgb("#FAFAFC").setFill()
    background.fill()

    drawRadialGlow(
        center: NSPoint(x: 110, y: 20),
        radius: 560,
        color: srgb("#8C7EEA", alpha: 0.2),
        canvasHeight: canvasHeight
    )
    drawRadialGlow(
        center: NSPoint(x: designWidth - 90, y: designHeight - 10),
        radius: 500,
        color: srgb("#7DACE8", alpha: 0.16),
        canvasHeight: canvasHeight
    )
    drawRadialGlow(
        center: NSPoint(x: 520, y: 610),
        radius: 420,
        color: srgb("#F0E2D6", alpha: 0.26),
        canvasHeight: canvasHeight
    )
}

private func drawBrandLockup(icon: NSImage, canvasHeight: CGFloat) {
    let iconTile = NSRect(x: 72, y: canvasHeight - 58 - 54, width: 54, height: 54)
    icon.draw(
        in: iconTile,
        from: .zero,
        operation: .sourceOver,
        fraction: 1,
        respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high]
    )

    _ = drawText(
        TextLine(
            text: "NewShot",
            font: .systemFont(ofSize: 29, weight: .bold),
            color: srgb("#111114"),
            originX: 140,
            top: 64,
            width: 300,
            tracking: -0.6,
            canvasHeight: canvasHeight
        ))

    // Availability dot and eyebrow.
    let dot = NSBezierPath(ovalIn: NSRect(x: 74, y: canvasHeight - 145 - 7, width: 7, height: 7))
    srgb("#5145AE").setFill()
    dot.fill()

    _ = drawText(
        TextLine(
            text: "MACOS · OFFLINE-FIRST · APACHE-2.0",
            font: .systemFont(ofSize: 14, weight: .semibold),
            color: srgb("#73737D"),
            originX: 92,
            top: 134,
            width: 520,
            tracking: 1.1,
            canvasHeight: canvasHeight
        ))
}

private func drawHeadline(canvasHeight: CGFloat) {
    _ = drawText(
        TextLine(
            text: "Beyond a",
            font: .systemFont(ofSize: 74, weight: .bold),
            color: srgb("#111114"),
            originX: 72,
            top: 178,
            width: 640,
            lineHeight: 78,
            tracking: -2.4,
            canvasHeight: canvasHeight
        ))
    _ = drawText(
        TextLine(
            text: "screenshot.",
            font: .systemFont(ofSize: 74, weight: .bold),
            color: srgb("#5145AE"),
            originX: 72,
            top: 256,
            width: 640,
            lineHeight: 78,
            tracking: -2.4,
            canvasHeight: canvasHeight
        ))

    _ = drawText(
        TextLine(
            text: "Capture, create, and share in one workflow.\nRecognition stays on your Mac.",
            font: .systemFont(ofSize: 20, weight: .regular),
            color: srgb("#6F6F79"),
            originX: 72,
            top: 368,
            width: 560,
            lineHeight: 30,
            canvasHeight: canvasHeight
        ))
}

private func drawDomainCapsule(canvasHeight: CGFloat) {
    let domainFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    let domain = NSAttributedString(
        string: "blackkcold.github.io/",
        attributes: [.font: domainFont, .foregroundColor: srgb("#3F3F46")]
    )
    let repo = NSAttributedString(
        string: "newshot",
        attributes: [.font: domainFont, .foregroundColor: srgb("#5145AE")]
    )
    let pillText = NSMutableAttributedString()
    pillText.append(domain)
    pillText.append(repo)
    let pillWidth = ceil(pillText.size().width) + 28
    let pillRect = NSRect(x: 72, y: canvasHeight - 484 - 38, width: pillWidth, height: 38)
    srgb("#FFFFFF", alpha: 0.62).setFill()
    roundedRect(pillRect, radius: 19).fill()
    srgb("#111114", alpha: 0.10).setStroke()
    let pillBorder = roundedRect(pillRect, radius: 19)
    pillBorder.lineWidth = 1
    pillBorder.stroke()
    pillText.draw(
        at: NSPoint(x: pillRect.minX + 14, y: pillRect.minY + 10)
    )
}

private func drawProductNote(canvasHeight: CGFloat) {
    _ = drawText(
        TextLine(
            text: "UNIVERSAL · NO TELEMETRY",
            font: .systemFont(ofSize: 12, weight: .semibold),
            color: srgb("#9B9BA4"),
            originX: 860,
            top: 64,
            width: 270,
            tracking: 1,
            canvasHeight: canvasHeight
        ))
}

private func drawOrbitIcon(icon: NSImage, canvasHeight: CGFloat) {
    let ringCenter = NSPoint(x: 946, y: canvasHeight - 316)
    for (radius, alpha, lineWidth) in [
        (CGFloat(238), CGFloat(0.13), CGFloat(1.5)),
        (CGFloat(282), CGFloat(0.07), CGFloat(1)),
    ] {
        let ring = NSBezierPath(
            ovalIn: NSRect(
                x: ringCenter.x - radius,
                y: ringCenter.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
        srgb("#5145AE", alpha: alpha).setStroke()
        ring.lineWidth = lineWidth
        ring.stroke()
    }

    let shadow = NSShadow()
    shadow.shadowColor = srgb("#26214A", alpha: 0.20)
    shadow.shadowBlurRadius = 34
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let largeIcon = NSRect(x: 778, y: canvasHeight - 154 - 330, width: 330, height: 330)
    icon.draw(
        in: largeIcon,
        from: .zero,
        operation: .sourceOver,
        fraction: 1,
        respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high]
    )
    NSGraphicsContext.restoreGraphicsState()
}

private func drawActionBar(canvasHeight: CGFloat) {
    let barRect = NSRect(x: 786, y: canvasHeight - 520 - 50, width: 326, height: 50)
    srgb("#FFFFFF", alpha: 0.82).setFill()
    roundedRect(barRect, radius: 14).fill()
    srgb("#111114", alpha: 0.10).setStroke()
    let barBorder = roundedRect(barRect, radius: 14)
    barBorder.lineWidth = 1
    barBorder.stroke()

    let labels: [(String, String)] = [
        ("Copy", "↵"),
        ("Barcode", "S"),
        ("Edit", "E"),
        ("Pin", "⌘P"),
    ]
    var cursor = barRect.minX + 14
    for (label, key) in labels {
        let labelFont = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let keyFont = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        let labelText = NSAttributedString(
            string: label,
            attributes: [.font: labelFont, .foregroundColor: srgb("#111114")]
        )
        let keyText = NSAttributedString(
            string: " " + key,
            attributes: [.font: keyFont, .foregroundColor: srgb("#5145AE")]
        )
        labelText.draw(at: NSPoint(x: cursor, y: barRect.minY + 18))
        let labelWidth = labelText.size().width
        keyText.draw(at: NSPoint(x: cursor + labelWidth, y: barRect.minY + 19))
        cursor += labelWidth + keyText.size().width + 22
    }
}

private func render(icon: NSImage, output: Output, root: URL) -> Bool {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: output.width,
            pixelsHigh: output.height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
    else {
        FileHandle.standardError.write(Data("Could not allocate bitmap for \(output.path)\n".utf8))
        return false
    }
    bitmap.size = NSSize(width: output.width, height: output.height)

    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        FileHandle.standardError.write(Data("Could not create graphics context for \(output.path)\n".utf8))
        return false
    }

    let width = CGFloat(output.width)
    let height = CGFloat(output.height)
    let scale = min(width / designWidth, height / designHeight)
    let offsetX = (width - designWidth * scale) / 2
    let offsetY = (height - designHeight * scale) / 2

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    srgb("#FAFAFC").setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()

    let transform = NSAffineTransform()
    transform.translateX(by: offsetX, yBy: offsetY)
    transform.scale(by: scale)
    transform.concat()

    drawCard(icon: icon, canvasWidth: designWidth, canvasHeight: designHeight)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("Could not encode PNG for \(output.path)\n".utf8))
        return false
    }

    let destination = root.appendingPathComponent(output.path)
    do {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: destination, options: .atomic)
        print("Wrote \(output.path) (\(output.width)x\(output.height))")
        return true
    } catch {
        FileHandle.standardError.write(Data("Could not write \(output.path): \(error)\n".utf8))
        return false
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconURL = root.appendingPathComponent("App/SnapGlass/Resources/AppIcon.svg")
guard let icon = NSImage(contentsOf: iconURL) else {
    FileHandle.standardError.write(Data("Could not load \(iconURL.path)\n".utf8))
    exit(1)
}

var allSucceeded = true
for output in outputs where !render(icon: icon, output: output, root: root) {
    allSucceeded = false
}

exit(allSucceeded ? 0 : 1)
