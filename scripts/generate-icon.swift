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

    // macOS app icon outer padding (~9.5%)
    let inset = s * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.035, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Rich dark carbon background with subtle warm top-left glow
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1),
        CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )

    // 2x2 modular mini-app tiles inside MiniBox
    let gridInset = cardRect.width * 0.16
    let gap = cardRect.width * 0.07
    let tileSize = (cardRect.width - gridInset * 2 - gap) / 2
    let tileRadius = tileSize * 0.26

    let baseX = cardRect.minX + gridInset
    let baseY = cardRect.minY + gridInset

    // Top-left hero tile (SnapShot coral-orange gradient)
    let tlRect = CGRect(x: baseX, y: baseY + tileSize + gap, width: tileSize, height: tileSize)
    let tlPath = CGPath(roundedRect: tlRect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(tlPath)
    ctx.clip()
    let heroColors = [
        CGColor(red: 1.00, green: 0.32, blue: 0.24, alpha: 1),
        CGColor(red: 1.00, green: 0.62, blue: 0.16, alpha: 1)
    ] as CFArray
    let heroGrad = CGGradient(colorsSpace: cs, colors: heroColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        heroGrad,
        start: CGPoint(x: tlRect.minX, y: tlRect.maxY),
        end: CGPoint(x: tlRect.maxX, y: tlRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Other 3 modular tiles
    let otherTiles: [(CGRect, CGColor)] = [
        (CGRect(x: baseX + tileSize + gap, y: baseY + tileSize + gap, width: tileSize, height: tileSize),
         CGColor(red: 0.16, green: 0.56, blue: 1.00, alpha: 0.92)),
        (CGRect(x: baseX, y: baseY, width: tileSize, height: tileSize),
         CGColor(red: 0.20, green: 0.80, blue: 0.45, alpha: 0.90)),
        (CGRect(x: baseX + tileSize + gap, y: baseY, width: tileSize, height: tileSize),
         CGColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 0.14))
    ]

    for (rect, color) in otherTiles {
        let p = CGPath(roundedRect: rect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    // Crisp plus glyph inside bottom-right "extensible" tile
    let brRect = otherTiles[2].0
    let plusLen = tileSize * 0.36
    let plusThick = max(2, tileSize * 0.095)
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.85))
    ctx.fill(CGRect(x: brRect.midX - plusLen / 2, y: brRect.midY - plusThick / 2, width: plusLen, height: plusThick))
    ctx.fill(CGRect(x: brRect.midX - plusThick / 2, y: brRect.midY - plusLen / 2, width: plusThick, height: plusLen))

    // Subtle glass rim
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.5, s * 0.008))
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
