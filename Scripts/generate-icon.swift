#!/usr/bin/env swift
// Run swift Scripts/generate-icon.swift to rebuild the app and menu bar
// assets from the same editable fingerprint mark.

import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments.first.map {
    URL(fileURLWithPath: $0).deletingLastPathComponent().deletingLastPathComponent().path
} ?? ".")
let packaging = root.appendingPathComponent("Packaging")
let iconset = packaging.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let artwork = try String(contentsOf: packaging.appendingPathComponent("FreshLock.svg"), encoding: .utf8)
guard let icon = NSImage(data: Data(artwork.utf8)),
      let start = artwork.range(of: "<g "),
      let end = artwork.range(of: "</g>")
else {
    throw CocoaError(.fileReadCorruptFile)
}

/// The menu bar tints the alpha channel. Omit the tile and fit the ridges
/// to the available height so the same mark reads at 18 points.
let template = """
<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="12 12 76 76">
\(artwork[start.lowerBound ..< end.upperBound])
</svg>
"""
guard let menuIcon = NSImage(data: Data(template.utf8)) else {
    throw CocoaError(.fileReadCorruptFile)
}

func writePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.shouldAntialias = true
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    image.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
        from: .zero,
        operation: .copy,
        fraction: 1
    )
    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: url)
}

let variants: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]
for (px, name) in variants {
    try writePNG(icon, pixels: px, to: iconset.appendingPathComponent(name))
}

try writePNG(menuIcon, pixels: 36, to: packaging.appendingPathComponent("FreshLockTemplate.png"))

print("Wrote \(variants.count) PNGs to \(iconset.path)")

let icns = packaging.appendingPathComponent("AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(1)
}

print("Wrote \(icns.path)")
