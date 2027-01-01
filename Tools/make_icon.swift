#!/usr/bin/env swift
// 生成 DisplaySteward 的 icon.png（256）与 Resources/AppIcon.icns。
// 用法（在仓库根目录）：swift Tools/make_icon.swift

import AppKit
import Foundation

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath)

func makeIcon(pixelSize: Int) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    let s = CGFloat(pixelSize)
    let inset = s * 0.06
    let bgRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = bgRect.width * 0.235
    let background = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    // Deep slate-blue gradient, echoing the popover's app glyph.
    let top = NSColor(srgbRed: 0.34, green: 0.47, blue: 0.69, alpha: 1)
    let bottom = NSColor(srgbRed: 0.10, green: 0.16, blue: 0.28, alpha: 1)
    if let gradient = NSGradient(starting: top, ending: bottom) {
        gradient.draw(in: background, angle: -90)
    }

    // Soft top sheen that fades smoothly toward the bottom.
    if let sheen = NSGradient(
        colors: [
            NSColor.white.withAlphaComponent(0.15),
            NSColor.white.withAlphaComponent(0.0),
        ]
    ) {
        NSGraphicsContext.saveGraphicsState()
        background.addClip()
        sheen.draw(in: bgRect, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
    }

    // Subtle inner rim highlight.
    let rim = NSBezierPath(
        roundedRect: bgRect.insetBy(dx: s * 0.007, dy: s * 0.007),
        xRadius: radius - s * 0.007,
        yRadius: radius - s * 0.007
    )
    NSColor.white.withAlphaComponent(0.16).setStroke()
    rim.lineWidth = s * 0.008
    rim.stroke()

    // Glyph: the same SF Symbol used in the menu bar popover.
    let symbolSize = s * 0.46
    let config = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.white]))
    if let symbol = NSImage(systemSymbolName: "display.2", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let natural = symbol.size
        let maxWidth = s * 0.52
        let maxHeight = s * 0.42
        let scale = min(maxWidth / max(natural.width, 1), maxHeight / max(natural.height, 1))
        let drawSize = NSSize(width: natural.width * scale, height: natural.height * scale)
        let rect = NSRect(
            x: (s - drawSize.width) / 2,
            y: (s - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
        shadow.shadowBlurRadius = s * 0.022
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.010)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make_icon", code: 1)
    }
    try data.write(to: url)
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

let tempDir = fileManager.temporaryDirectory.appendingPathComponent("DisplaySteward-\(UUID().uuidString)")
let iconset = tempDir.appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: tempDir) }

for (name, px) in sizes {
    guard let rep = makeIcon(pixelSize: px) else {
        fputs("failed to render \(px)px icon\n", stderr)
        exit(1)
    }
    try writePNG(rep, to: iconset.appendingPathComponent(name))
    if px == 256 {
        try writePNG(rep, to: root.appendingPathComponent("icon.png"))
    }
}

let resources = root.appendingPathComponent("Resources")
try fileManager.createDirectory(at: resources, withIntermediateDirectories: true)
let icns = resources.appendingPathComponent("AppIcon.icns")

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}
print("Wrote icon.png and Resources/AppIcon.icns")
