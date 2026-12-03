#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// 用 CoreGraphics 精确绘制 方案 D（Control Matrix）多分辨率 macOS AppIcon.iconset。
func drawControlMatrixIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    // CoreGraphics 坐标系默认原点在左下角；翻转为标准左上角原点，直接对齐 1024x1024 SVG 坐标。
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: size / 1024.0, y: -size / 1024.0)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    func fillColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
    }

    func drawRoundedRect(_ rect: CGRect, radius: CGFloat, fill: CGColor, stroke: CGColor? = nil, lineWidth: CGFloat = 0) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        if let stroke, lineWidth > 0 {
            ctx.addPath(path)
            ctx.setStrokeColor(stroke)
            ctx.setLineWidth(lineWidth)
            ctx.strokePath()
        }
    }

    // 1. macOS 标准 824x824 居中圆角底板（带极克制投影）
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 28, color: fillColor(0, 0, 0, 0.28))
    drawRoundedRect(
        CGRect(x: 100, y: 100, width: 824, height: 824),
        radius: 185,
        fill: fillColor(20, 22, 26)
    )
    ctx.restoreGState()

    // 细描边
    drawRoundedRect(
        CGRect(x: 107, y: 107, width: 810, height: 810),
        radius: 178,
        fill: fillColor(20, 22, 26, 0),
        stroke: fillColor(42, 46, 55),
        lineWidth: 14
    )

    let darkTile = fillColor(35, 39, 48)
    let darkTileStroke = fillColor(54, 60, 74)
    let lightFg = fillColor(242, 244, 248)
    let accentBlue = fillColor(15, 108, 189)
    let darkFg = fillColor(20, 22, 26)

    // 2. 左上模块：十字方向键
    drawRoundedRect(CGRect(x: 224, y: 224, width: 260, height: 260), radius: 68, fill: darkTile, stroke: darkTileStroke, lineWidth: 10)
    ctx.setStrokeColor(lightFg)
    ctx.setLineWidth(30)
    ctx.setLineCap(.round)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 354, y: 292)); ctx.addLine(to: CGPoint(x: 354, y: 416))
    ctx.move(to: CGPoint(x: 292, y: 354)); ctx.addLine(to: CGPoint(x: 416, y: 354))
    ctx.strokePath()

    // 3. 右上模块：主题蓝语音/当前方案激活块
    drawRoundedRect(CGRect(x: 540, y: 224, width: 260, height: 260), radius: 68, fill: accentBlue)
    drawRoundedRect(CGRect(x: 653, y: 286, width: 34, height: 136), radius: 17, fill: fillColor(255, 255, 255))
    drawRoundedRect(CGRect(x: 598, y: 320, width: 30, height: 68), radius: 15, fill: fillColor(255, 255, 255, 0.82))
    drawRoundedRect(CGRect(x: 712, y: 320, width: 30, height: 68), radius: 15, fill: fillColor(255, 255, 255, 0.82))

    // 4. 左下模块：控制器圆环按钮
    drawRoundedRect(CGRect(x: 224, y: 540, width: 260, height: 260), radius: 68, fill: darkTile, stroke: darkTileStroke, lineWidth: 10)
    ctx.setStrokeColor(lightFg)
    ctx.setLineWidth(28)
    ctx.strokeEllipse(in: CGRect(x: 354 - 52, y: 670 - 52, width: 104, height: 104))

    // 5. 右下模块：亮色映射输出箭头块
    drawRoundedRect(CGRect(x: 540, y: 540, width: 260, height: 260), radius: 68, fill: lightFg)
    ctx.setStrokeColor(darkFg)
    ctx.setLineWidth(28)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 616, y: 670)); ctx.addLine(to: CGPoint(x: 724, y: 670))
    ctx.move(to: CGPoint(x: 690, y: 632)); ctx.addLine(to: CGPoint(x: 728, y: 670)); ctx.addLine(to: CGPoint(x: 690, y: 708))
    ctx.strokePath()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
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
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
        from: .zero,
        operation: .copy,
        fraction: 1.0
    )
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try data.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-dir>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: args[1], isDirectory: true)
let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let master = drawControlMatrixIcon(size: 1024)
let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    try savePNG(master, pixels: px, to: iconsetDir.appendingPathComponent(filename))
}
try savePNG(master, pixels: 1024, to: outDir.appendingPathComponent("AppIcon-1024.png"))
print("Generated iconset at \(iconsetDir.path)")
