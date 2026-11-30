#!/usr/bin/env swift

import AppKit

let fileManager = FileManager.default
let packaging = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("packaging", isDirectory: true)
let temporaryDirectory = fileManager.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
let iconset = temporaryDirectory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: temporaryDirectory) }

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func drawIcon(pixelSize: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixelSize, pixelsHigh: pixelSize,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(pixelSize) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(
        roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 182, yRadius: 182
    )
    NSGradient(
        starting: color(0.20, 0.39, 0.76), ending: color(0.075, 0.13, 0.34)
    )!.draw(in: tile, angle: -65)
    if pixelSize >= 64 {
        let rim = NSBezierPath(
            roundedRect: NSRect(x: 102, y: 102, width: 820, height: 820), xRadius: 180, yRadius: 180
        )
        color(0.71, 0.84, 1, alpha: 0.24).setStroke()
        rim.lineWidth = 4
        rim.stroke()
    }

    // macwindow.on.rectangle places the rear window above and to the left.
    let lineWidth: CGFloat = pixelSize <= 32 ? 58 : 40
    let rearWindow = NSBezierPath(
        roundedRect: NSRect(x: 256, y: 400, width: 385, height: 292), xRadius: 58, yRadius: 58
    )
    color(0.68, 0.80, 1).setStroke()
    rearWindow.lineWidth = lineWidth
    rearWindow.stroke()

    let frontWindow = NSBezierPath(
        roundedRect: NSRect(x: 383, y: 307, width: 385, height: 292), xRadius: 58, yRadius: 58
    )
    NSGradient(
        starting: color(0.19, 0.33, 0.66), ending: color(0.11, 0.20, 0.45)
    )!.draw(in: frontWindow, angle: -65)
    let foreground = color(0.96, 0.98, 1)
    foreground.setStroke()
    frontWindow.lineWidth = lineWidth
    frontWindow.stroke()

    foreground.setFill()
    let dotDiameter: CGFloat = pixelSize <= 32 ? 56 : 36
    for center in [CGFloat(465), 540, 615] {
        NSBezierPath(ovalIn: NSRect(
            x: center - dotDiameter / 2, y: 516 - dotDiameter / 2,
            width: dotDiameter, height: dotDiameter
        )).fill()
    }

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

for pointSize in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let filename = "icon_\(pointSize)x\(pointSize)\(suffix).png"
        try drawIcon(pixelSize: pointSize * scale).write(to: iconset.appendingPathComponent(filename))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
let compiledIcon = temporaryDirectory.appendingPathComponent("AppIcon.icns")
iconutil.arguments = ["--convert", "icns", "--output", compiledIcon.path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    exit(iconutil.terminationStatus)
}
try Data(contentsOf: compiledIcon).write(to: packaging.appendingPathComponent("AppIcon.icns"), options: .atomic)
try drawIcon(pixelSize: 512).write(to: packaging.appendingPathComponent("AppIcon-preview.png"), options: .atomic)
