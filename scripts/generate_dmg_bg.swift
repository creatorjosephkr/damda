#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: generate_dmg_bg.swift <version> <out_1x_png> <out_2x_png> [arch_label]\n", stderr)
    exit(1)
}

let version = CommandLine.arguments[1]
let out1xPath = CommandLine.arguments[2]
let out2xPath = CommandLine.arguments[3]
let archLabel = CommandLine.arguments.count >= 5 ? CommandLine.arguments[4] : "Apple Silicon"

let canvasW: CGFloat = 660
let canvasH: CGFloat = 440

func rectFromTop(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> NSRect {
    NSRect(x: x, y: canvasH - y - h, width: w, height: h)
}

func pointFromTop(x: CGFloat, y: CGFloat) -> NSPoint {
    NSPoint(x: x, y: canvasH - y)
}

func renderDMGBackground(scale: Int, outputPath: String) throws {
    let pixelW = Int(canvasW) * scale
    let pixelH = Int(canvasH) * scale

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelW,
        pixelsHigh: pixelH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Failed to create NSBitmapImageRep")
    }
    rep.size = NSSize(width: canvasW, height: canvasH)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Failed to create NSGraphicsContext")
    }
    NSGraphicsContext.current = ctx
    ctx.shouldAntialias = true
    ctx.imageInterpolation = .high

    // 1. Crisp pure white canvas
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

    // 2. Subtle top cobalt radial wash
    let cobaltGlow = NSGradient(
        starting: NSColor(calibratedRed: 0.07, green: 0.45, blue: 0.92, alpha: 0.065),
        ending: NSColor(calibratedRed: 0.07, green: 0.45, blue: 0.92, alpha: 0.0)
    )!
    cobaltGlow.draw(
        fromCenter: pointFromTop(x: canvasW / 2, y: 20),
        radius: 0,
        toCenter: pointFromTop(x: canvasW / 2, y: 20),
        radius: 340,
        options: []
    )

    // 3. Header: "담다" + "damda v<version>" pill centered
    let titleFont = NSFont.systemFont(ofSize: 27, weight: .bold)
    let titleColor = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1.0)
    let titleAttr: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: titleColor
    ]
    let titleStr = NSAttributedString(string: "담다", attributes: titleAttr)
    let titleSize = titleStr.size()

    let pillFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    let pillTextColor = NSColor(calibratedRed: 0.25, green: 0.30, blue: 0.38, alpha: 1.0)
    let pillStr = NSAttributedString(
        string: "damda v\(version)",
        attributes: [.font: pillFont, .foregroundColor: pillTextColor]
    )
    let pillTextSize = pillStr.size()
    let pillW = pillTextSize.width + 18
    let pillH: CGFloat = 24
    let gap: CGFloat = 10
    let headerTotalW = titleSize.width + gap + pillW
    let headerStartX = (canvasW - headerTotalW) / 2

    let titleYTop: CGFloat = 34
    titleStr.draw(at: NSPoint(x: headerStartX, y: canvasH - titleYTop - titleSize.height))

    let pillYTop = titleYTop + (titleSize.height - pillH) / 2 + 1
    let pillRect = rectFromTop(x: headerStartX + titleSize.width + gap, y: pillYTop, w: pillW, h: pillH)
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
    NSColor(calibratedRed: 0.925, green: 0.933, blue: 0.949, alpha: 1.0).setFill()
    pillPath.fill()
    NSColor(calibratedRed: 0.86, green: 0.88, blue: 0.91, alpha: 1.0).setStroke()
    pillPath.lineWidth = 1
    pillPath.stroke()

    pillStr.draw(at: NSPoint(
        x: pillRect.minX + (pillW - pillTextSize.width) / 2,
        y: pillRect.minY + (pillH - pillTextSize.height) / 2 + 0.5
    ))

    // Subtitle
    let subtitleParagraph = NSMutableParagraphStyle()
    subtitleParagraph.alignment = .center
    let subtitleStr = NSAttributedString(
        string: "아이콘을 응용 프로그램 폴더로 드래그하여 설치하세요",
        attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium),
            .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.45, blue: 0.50, alpha: 1.0),
            .paragraphStyle: subtitleParagraph
        ]
    )
    let subtitleSize = subtitleStr.size()
    subtitleStr.draw(in: rectFromTop(x: 40, y: 74, w: canvasW - 80, h: subtitleSize.height + 4))

    // 4. Left card (App source card)
    let cardYTop: CGFloat = 124
    let cardW: CGFloat = 212
    let cardH: CGFloat = 216

    let leftCardRect = rectFromTop(x: 69, y: cardYTop, w: cardW, h: cardH)
    let leftCardPath = NSBezierPath(roundedRect: leftCardRect, xRadius: 20, yRadius: 20)
    NSColor(calibratedRed: 0.965, green: 0.969, blue: 0.976, alpha: 1.0).setFill()
    leftCardPath.fill()
    NSColor(calibratedRed: 0.898, green: 0.908, blue: 0.925, alpha: 1.0).setStroke()
    leftCardPath.lineWidth = 1.2
    leftCardPath.stroke()

    // Subtle white halo behind app icon (center at 175, 218 from top)
    let haloRadius: CGFloat = 68
    let leftHaloRect = rectFromTop(x: 175 - haloRadius, y: 218 - haloRadius, w: haloRadius * 2, h: haloRadius * 2)
    let leftHaloPath = NSBezierPath(ovalIn: leftHaloRect)
    NSColor.white.withAlphaComponent(0.92).setFill()
    leftHaloPath.fill()

    // 5. Right card (Applications drop-target card)
    let rightCardRect = rectFromTop(x: 379, y: cardYTop, w: cardW, h: cardH)
    let rightCardPath = NSBezierPath(roundedRect: rightCardRect, xRadius: 20, yRadius: 20)
    NSColor(calibratedRed: 0.965, green: 0.980, blue: 1.0, alpha: 1.0).setFill()
    rightCardPath.fill()

    NSColor(calibratedRed: 0.07, green: 0.45, blue: 0.92, alpha: 0.38).setStroke()
    rightCardPath.lineWidth = 1.6
    let dashPattern: [CGFloat] = [7, 5]
    rightCardPath.setLineDash(dashPattern, count: 2, phase: 0)
    rightCardPath.stroke()

    let rightHaloRect = rectFromTop(x: 485 - haloRadius, y: 218 - haloRadius, w: haloRadius * 2, h: haloRadius * 2)
    let rightHaloPath = NSBezierPath(ovalIn: rightHaloRect)
    NSColor.white.withAlphaComponent(0.95).setFill()
    rightHaloPath.fill()

    // 6. Center cobalt-blue drag arrow pill
    let arrowCenterX: CGFloat = 330
    let arrowCenterYTop: CGFloat = 222
    let badgeW: CGFloat = 56
    let badgeH: CGFloat = 36
    let arrowPillRect = rectFromTop(
        x: arrowCenterX - badgeW / 2,
        y: arrowCenterYTop - badgeH / 2,
        w: badgeW,
        h: badgeH
    )
    let arrowPillPath = NSBezierPath(roundedRect: arrowPillRect, xRadius: badgeH / 2, yRadius: badgeH / 2)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedRed: 0.07, green: 0.45, blue: 0.92, alpha: 0.25)
    shadow.shadowBlurRadius = 10
    shadow.shadowOffset = NSSize(width: 0, height: -3)
    shadow.set()

    let arrowGradient = NSGradient(
        starting: NSColor(calibratedRed: 0.11, green: 0.50, blue: 0.96, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.04, green: 0.28, blue: 0.72, alpha: 1.0)
    )!
    arrowGradient.draw(in: arrowPillPath, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Vector arrow chevron inside pill
    let arrowCenterAppKit = pointFromTop(x: arrowCenterX, y: arrowCenterYTop)
    let arrowStroke = NSBezierPath()
    arrowStroke.move(to: NSPoint(x: arrowCenterAppKit.x - 10, y: arrowCenterAppKit.y))
    arrowStroke.line(to: NSPoint(x: arrowCenterAppKit.x + 9, y: arrowCenterAppKit.y))
    arrowStroke.move(to: NSPoint(x: arrowCenterAppKit.x + 3, y: arrowCenterAppKit.y + 6.5))
    arrowStroke.line(to: NSPoint(x: arrowCenterAppKit.x + 10, y: arrowCenterAppKit.y))
    arrowStroke.line(to: NSPoint(x: arrowCenterAppKit.x + 3, y: arrowCenterAppKit.y - 6.5))
    arrowStroke.lineWidth = 2.6
    arrowStroke.lineCapStyle = .round
    arrowStroke.lineJoinStyle = .round
    NSColor.white.setStroke()
    arrowStroke.stroke()

    // 7. Bottom footer strip
    let footerParagraph = NSMutableParagraphStyle()
    footerParagraph.alignment = .center
    let footerStr = NSAttributedString(
        string: "Windows 10/11 UEFI 설치 USB 제작 · macOS 14.0+ (\(archLabel))",
        attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(calibratedRed: 0.44, green: 0.47, blue: 0.53, alpha: 1.0),
            .paragraphStyle: footerParagraph
        ]
    )
    let footerTextSize = footerStr.size()
    let footerPillW = footerTextSize.width + 28
    let footerPillH: CGFloat = 28
    let footerRect = rectFromTop(
        x: (canvasW - footerPillW) / 2,
        y: 376,
        w: footerPillW,
        h: footerPillH
    )
    let footerPath = NSBezierPath(roundedRect: footerRect, xRadius: footerPillH / 2, yRadius: footerPillH / 2)
    NSColor(calibratedRed: 0.965, green: 0.969, blue: 0.976, alpha: 1.0).setFill()
    footerPath.fill()
    NSColor(calibratedRed: 0.898, green: 0.908, blue: 0.925, alpha: 1.0).setStroke()
    footerPath.lineWidth = 1
    footerPath.stroke()

    footerStr.draw(at: NSPoint(
        x: footerRect.minX + (footerPillW - footerTextSize.width) / 2,
        y: footerRect.minY + (footerPillH - footerTextSize.height) / 2 + 0.5
    ))

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    try pngData.write(to: URL(fileURLWithPath: outputPath))
}

try renderDMGBackground(scale: 1, outputPath: out1xPath)
try renderDMGBackground(scale: 2, outputPath: out2xPath)
