#!/usr/bin/env swift
// 生成 DisplaySteward 的 icon.png（256）与 Resources/AppIcon.icns。
// 用法（在仓库根目录）：swift Tools/make_icon.swift
//
// 图标概念（与 Spacedown 同一套语言：炭灰底 + 纯白线条）：
// 一块亮着的显示屏（亮白描边 + 淡色玻璃底）叠在一台只剩暗描边的「已断开」显示屏前面。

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

    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(
            roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s),
            xRadius: radius * s,
            yRadius: radius * s
        )
    }

    // MARK: Charcoal squircle (same tone as Spacedown's icon)

    let inset: CGFloat = 0.05
    let bgRect = NSRect(x: inset * s, y: inset * s, width: (1 - inset * 2) * s, height: (1 - inset * 2) * s)
    let bgRadius = bgRect.width * 0.225
    let background = NSBezierPath(roundedRect: bgRect, xRadius: bgRadius, yRadius: bgRadius)

    if let gradient = NSGradient(
        starting: color(0.262, 0.262, 0.271),
        ending: color(0.165, 0.165, 0.176)
    ) {
        gradient.draw(in: background, angle: -90)
    }

    let white = NSColor.white

    // The glyph is designed in its own 0..1 box and then scaled about its
    // optical centre, leaving generous breathing room inside the squircle
    // (about 22% of the canvas on the left/right, 27% top/bottom).
    let glyphScale: CGFloat = 0.76
    let glyphCenter = CGPoint(x: 0.5035, y: 0.5235)
    let glyphLineWidth: CGFloat = 0.035
    let ghostLineWidth: CGFloat = 0.0235

    func glyph(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        let cx = 0.5 + (x + w / 2 - glyphCenter.x) * glyphScale
        let cy = 0.5 + (y + h / 2 - glyphCenter.y) * glyphScale
        let width = w * glyphScale
        let height = h * glyphScale
        return rounded(cx - width / 2, cy - height / 2, width, height, radius * glyphScale)
    }

    // MARK: Parked display (dim outline only)

    let ghostScreen = glyph(0.135, 0.505, 0.40, 0.30, 0.062)
    white.withAlphaComponent(0.36).setStroke()
    ghostScreen.lineWidth = s * ghostLineWidth
    ghostScreen.stroke()

    // MARK: Lit display (bright outline, faint glass fill, solid stand)

    let screen = glyph(0.325, 0.36, 0.54, 0.335, 0.07)
    white.withAlphaComponent(0.10).setFill()
    screen.fill()
    white.setStroke()
    screen.lineWidth = s * glyphLineWidth
    screen.stroke()

    white.setFill()
    glyph(0.552, 0.276, 0.086, 0.105, 0.0).fill()           // neck
    glyph(0.4525, 0.228, 0.285, 0.052, 0.026).fill()        // base pill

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
