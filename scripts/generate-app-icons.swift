import AppKit
import Foundation

struct IconSize {
    let filename: String
    let pixels: Int
}

let iconSizes = [
    IconSize(filename: "icon_16x16.png", pixels: 16),
    IconSize(filename: "icon_16x16@2x.png", pixels: 32),
    IconSize(filename: "icon_32x32.png", pixels: 32),
    IconSize(filename: "icon_32x32@2x.png", pixels: 64),
    IconSize(filename: "icon_128x128.png", pixels: 128),
    IconSize(filename: "icon_128x128@2x.png", pixels: 256),
    IconSize(filename: "icon_256x256.png", pixels: 256),
    IconSize(filename: "icon_256x256@2x.png", pixels: 512),
    IconSize(filename: "icon_512x512.png", pixels: 512),
    IconSize(filename: "icon_512x512@2x.png", pixels: 1024),
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(EXIT_FAILURE)
}

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repositoryURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let resourcesURL = repositoryURL.appendingPathComponent("App/SnapGlass/Resources", isDirectory: true)
let sourceURL = resourcesURL.appendingPathComponent("AppIcon.svg")
let iconsetURL = resourcesURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icnsURL = resourcesURL.appendingPathComponent("AppIcon.icns")

do {
    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
} catch {
    fail("could not create \(iconsetURL.path): \(error)")
}

guard let sourceImage = NSImage(contentsOf: sourceURL) else {
    fail("could not load SVG source at \(sourceURL.path)")
}
guard sourceImage.size.width > 0, sourceImage.size.width == sourceImage.size.height else {
    fail("AppIcon.svg must have a non-zero square canvas; got \(sourceImage.size)")
}

for iconSize in iconSizes {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: iconSize.pixels,
            pixelsHigh: iconSize.pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
    else {
        fail("could not allocate \(iconSize.pixels)x\(iconSize.pixels) bitmap")
    }

    bitmap.size = NSSize(width: iconSize.pixels, height: iconSize.pixels)
    guard let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fail("could not create graphics context for \(iconSize.filename)")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsContext
    graphicsContext.imageInterpolation = .high
    NSColor.clear.set()
    NSRect(origin: .zero, size: bitmap.size).fill()
    sourceImage.draw(
        in: NSRect(origin: .zero, size: bitmap.size),
        from: NSRect(origin: .zero, size: sourceImage.size),
        operation: .sourceOver,
        fraction: 1
    )
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
        fail("could not encode \(iconSize.filename)")
    }

    let outputURL = iconsetURL.appendingPathComponent(iconSize.filename)
    do {
        try pngData.write(to: outputURL, options: .atomic)
    } catch {
        fail("could not write \(outputURL.path): \(error)")
    }
    print("Generated \(iconSize.filename) (\(iconSize.pixels)x\(iconSize.pixels))")
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
do {
    try iconutil.run()
    iconutil.waitUntilExit()
} catch {
    fail("could not run iconutil: \(error)")
}
guard iconutil.terminationStatus == 0 else {
    fail("iconutil exited with status \(iconutil.terminationStatus)")
}
print("Generated \(icnsURL.path)")
