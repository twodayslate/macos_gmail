#!/usr/bin/env swift
import AppKit
import Foundation

// Original vector artwork, rendered at every native macOS icon size.
let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/AppIcon.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = AffineTransform(scale: CGFloat(pixels) / 1024)
        (transform as NSAffineTransform).concat()
        let tile = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 205, yRadius: 205)
        NSGradient(starting: NSColor(calibratedRed: 0.08, green: 0.15, blue: 0.30, alpha: 1),
                   ending: NSColor(calibratedRed: 0.19, green: 0.39, blue: 0.69, alpha: 1))!.draw(in: tile, angle: 65)
        let envelope = NSBezierPath(roundedRect: NSRect(x: 213, y: 299, width: 598, height: 400), xRadius: 65, yRadius: 65)
        NSColor(calibratedRed: 0.91, green: 0.96, blue: 1, alpha: 1).setFill(); envelope.fill()
        let flap = NSBezierPath(); flap.move(to: point(237, 668)); flap.line(to: point(479, 471))
        flap.curve(to: point(545, 471), controlPoint1: point(499, 453), controlPoint2: point(525, 453))
        flap.line(to: point(787, 668)); flap.lineWidth = 27; flap.lineJoinStyle = .round
        NSColor(calibratedRed: 0.24, green: 0.46, blue: 0.76, alpha: 1).setStroke(); flap.stroke()
        // The small moon badge identifies the adaptive appearance focus.
        let badge = NSBezierPath(ovalIn: NSRect(x: 669, y: 177, width: 210, height: 210))
        NSColor(calibratedRed: 0.07, green: 0.16, blue: 0.31, alpha: 1).setFill(); badge.fill()
        let moon = NSBezierPath(ovalIn: NSRect(x: 712, y: 222, width: 122, height: 122))
        NSColor(calibratedRed: 0.72, green: 0.86, blue: 1, alpha: 1).setFill(); moon.fill()
        let cutout = NSBezierPath(ovalIn: NSRect(x: 746, y: 250, width: 111, height: 111))
        NSColor(calibratedRed: 0.07, green: 0.16, blue: 0.31, alpha: 1).setFill(); cutout.fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let file = output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
