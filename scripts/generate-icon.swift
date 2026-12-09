#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard icon outer margin (~9.8%)
    let inset = s * 0.098
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft grounded shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.016), blur: s * 0.032, color: CGColor(gray: 0, alpha: 0.40))
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.09, green: 0.095, blue: 0.11, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Anodized dark graphite housing
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bodyColors = [
        CGColor(red: 0.175, green: 0.18, blue: 0.20, alpha: 1),
        CGColor(red: 0.095, green: 0.10, blue: 0.115, alpha: 1)
    ] as CFArray
    let bodyGrad = CGGradient(colorsSpace: cs, colors: bodyColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        bodyGrad,
        start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.midX, y: cardRect.minY),
        options: []
    )

    // Subtle machined inner tray
    let trayInset = cardRect.width * 0.11
    let trayRect = cardRect.insetBy(dx: trayInset, dy: trayInset)
    let trayRadius = trayRect.width * 0.18
    let trayPath = CGPath(roundedRect: trayRect, cornerWidth: trayRadius, cornerHeight: trayRadius, transform: nil)
    ctx.addPath(trayPath)
    ctx.setFillColor(CGColor(red: 0.055, green: 0.06, blue: 0.072, alpha: 0.85))
    ctx.fillPath()

    ctx.addPath(trayPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.07))
    ctx.setLineWidth(max(1, s * 0.005))
    ctx.strokePath()

    // Precision 2x2 modular grid inside tray
    let pad = trayRect.width * 0.105
    let gap = trayRect.width * 0.075
    let tileSize = (trayRect.width - pad * 2 - gap) / 2
    let tileRadius = tileSize * 0.22

    let x0 = trayRect.minX + pad
    let y0 = trayRect.minY + pad
    let x1 = x0 + tileSize + gap
    let y1 = y0 + tileSize + gap

    // Top-left signature module: Signal Vermilion (#E8452C -> #C9331E)
    let tlRect = CGRect(x: x0, y: y1, width: tileSize, height: tileSize)
    let tlPath = CGPath(roundedRect: tlRect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.006), blur: s * 0.025, color: CGColor(red: 0.91, green: 0.27, blue: 0.17, alpha: 0.45))
    ctx.addPath(tlPath)
    ctx.setFillColor(CGColor(red: 0.91, green: 0.27, blue: 0.17, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tlPath)
    ctx.clip()
    let vermilionGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.95, green: 0.33, blue: 0.22, alpha: 1),
            CGColor(red: 0.80, green: 0.20, blue: 0.12, alpha: 1)
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        vermilionGrad,
        start: CGPoint(x: tlRect.midX, y: tlRect.maxY),
        end: CGPoint(x: tlRect.midX, y: tlRect.minY),
        options: []
    )
    // Crisp top specular highlight on vermilion keycap
    ctx.addPath(tlPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.28))
    ctx.setLineWidth(max(1, s * 0.006))
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle precision dot in center of vermilion tile (Braun / camera shutter cue)
    let dotRadius = tileSize * 0.13
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.92))
    ctx.fillEllipse(in: CGRect(
        x: tlRect.midX - dotRadius,
        y: tlRect.midY - dotRadius,
        width: dotRadius * 2,
        height: dotRadius * 2
    ))

    // Three disciplined matte-anodized neutral modules (tonal hierarchy, zero rainbow clutter)
    let neutralTiles: [(CGRect, CGFloat, CGFloat)] = [
        (CGRect(x: x1, y: y1, width: tileSize, height: tileSize), 0.28, 0.14), // Top-right: medium steel
        (CGRect(x: x0, y: y0, width: tileSize, height: tileSize), 0.22, 0.10), // Bottom-left: brushed slate
        (CGRect(x: x1, y: y0, width: tileSize, height: tileSize), 0.15, 0.07)  // Bottom-right: subtle dark cell
    ]

    for (rect, fillGray, strokeAlpha) in neutralTiles {
        let p = CGPath(roundedRect: rect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()
        let grad = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: fillGray + 0.04, green: fillGray + 0.045, blue: fillGray + 0.06, alpha: 1),
                CGColor(red: fillGray - 0.03, green: fillGray - 0.025, blue: fillGray - 0.01, alpha: 1)
            ] as CFArray,
            locations: [0, 1]
        )!
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
        ctx.addPath(p)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: strokeAlpha))
        ctx.setLineWidth(max(1, s * 0.005))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Crisp outer rim bevel
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.2, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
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
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    let img = renderIcon(size: px)
    let rep = NSBitmapImageRep(cgImage: img)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(filename))
}
