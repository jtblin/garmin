#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: gen_assets.swift <project_root>\n", stderr)
    exit(1)
}
let root = URL(fileURLWithPath: args[1])
let drawablesDir = root.appendingPathComponent("resources/drawables")
let fontsDir = root.appendingPathComponent("resources/fonts")
try FileManager.default.createDirectory(at: drawablesDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)

// 1. Generate 60x60 launcher_icon.png (minimal Quipu cyan arc + clock mark)
func generateLauncherIcon() throws {
    let size = 60
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Black circular background
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 2, y: 2, width: 56, height: 56))

    // Cyan top and bottom arcs
    ctx.setStrokeColor(CGColor(red: 0.18, green: 0.83, blue: 0.75, alpha: 1))
    ctx.setLineWidth(3.5)
    ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: 30, y: 30), radius: 23.5, startAngle: CGFloat.pi * 0.25, endAngle: CGFloat.pi * 0.75, clockwise: false)
    ctx.strokePath()
    ctx.addArc(center: CGPoint(x: 30, y: 30), radius: 23.5, startAngle: CGFloat.pi * 1.25, endAngle: CGFloat.pi * 1.75, clockwise: false)
    ctx.strokePath()

    // Crisp "Q" center glyph
    let font = NSFont.systemFont(ofSize: 24, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]
    let str = NSAttributedString(string: "Q", attributes: attrs)
    let sz = str.size()
    str.draw(at: CGPoint(x: (60 - sz.width) / 2, y: (60 - sz.height) / 2))

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: drawablesDir.appendingPathComponent("launcher_icon.png"))
}

// 2. Generate AngelCode BMFont (.fnt + .png) compatible with Garmin Connect IQ
// White glyphs on black background (Connect IQ tints white glyphs via Graphics.setColor)
func generateBMFont(name: String, fontSize: CGFloat, weight: NSFont.Weight, chars: String, letterSpacing: Int = 0, tabularDigits: Bool = false) throws {
    let font = tabularDigits
        ? NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: weight)
        : NSFont.systemFont(ofSize: fontSize, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]

    let ascender = ceil(font.ascender)
    let descender = ceil(-font.descender)
    let lineHeight = Int(ascender + descender + 2)
    let base = Int(ascender + 1)

    struct GlyphInfo {
        let scalar: UnicodeScalar
        let width: Int
        let height: Int
        let xadvance: Int
        let x: Int
        let y: Int
    }

    let uniqueScalars = Array(Set(chars.unicodeScalars)).sorted { $0.value < $1.value }
    let pad = 2
    let atlasWidth = 256
    var curX = pad
    var curY = pad
    var glyphs: [GlyphInfo] = []

    for sc in uniqueScalars {
        let s = String(sc)
        let sz = (s as NSString).size(withAttributes: attrs)
        let w = max(Int(ceil(sz.width)), 1)
        let h = lineHeight
        if curX + w + pad > atlasWidth {
            curX = pad
            curY += lineHeight + pad
        }
        glyphs.append(GlyphInfo(scalar: sc, width: w, height: h, xadvance: w + letterSpacing, x: curX, y: curY))
        curX += w + pad
    }

    let atlasHeight = max(curY + lineHeight + pad, 32)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: atlasWidth,
        pixelsHigh: atlasHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    nsCtx.shouldAntialias = true
    NSGraphicsContext.current = nsCtx
    let cg = nsCtx.cgContext

    // Black opaque background (Garmin BMFont expects black bg, white fg)
    cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.fill(CGRect(x: 0, y: 0, width: atlasWidth, height: atlasHeight))

    for g in glyphs {
        let s = String(g.scalar) as NSString
        // NSBitmapImageRep uses bottom-left origin in NSGraphicsContext; flip Y for top-left BMFont coords
        let drawY = CGFloat(atlasHeight - g.y - g.height) + 1
        s.draw(at: CGPoint(x: CGFloat(g.x), y: drawY), withAttributes: attrs)
    }
    NSGraphicsContext.restoreGraphicsState()

    let pngName = "\(name).png"
    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: fontsDir.appendingPathComponent(pngName))

    var fnt = """
    info face="\(name)" size=\(Int(fontSize)) bold=\(weight == .bold || weight == .semibold ? 1 : 0) italic=0 charset="" unicode=1 stretchH=100 smooth=1 aa=1 padding=0,0,0,0 spacing=1,1
    common lineHeight=\(lineHeight) base=\(base) scaleW=\(atlasWidth) scaleH=\(atlasHeight) pages=1 packed=0
    page id=0 file="\(pngName)"
    chars count=\(glyphs.count)

    """
    for g in glyphs {
        fnt += "char id=\(g.scalar.value) x=\(g.x) y=\(g.y) width=\(g.width) height=\(g.height) xoffset=0 yoffset=0 xadvance=\(g.xadvance) page=0 chnl=15\n"
    }
    try fnt.write(to: fontsDir.appendingPathComponent("\(name).fnt"), atomically: true, encoding: .utf8)
}

try generateLauncherIcon()
// Crisp 12px uppercase micro-labels (STEPS, HR, KCAL, RAIN, TEMP, HUM, KNTS, SEC, ENERGY, PRESS, SUNRISE/SUNSET, date subtitle, arc %)
try generateBMFont(
    name: "micro_12",
    fontSize: 12,
    weight: .semibold,
    chars: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789%°:.-/ ",
    letterSpacing: 1,
    tabularDigits: false
)
// Trimmed 15px tabular numeric font (RAIN %, TEMP °, HUM %, KNTS, SEC, BATTERY %)
try generateBMFont(
    name: "label_15",
    fontSize: 15,
    weight: .semibold,
    chars: "0123456789%°-",
    letterSpacing: 0,
    tabularDigits: true
)
// Trimmed 23px tabular bold numeric font (STEPS, HR, KCAL, ENERGY, PRESS, SUNRISE/SUNSET HH:MM)
try generateBMFont(
    name: "value_23",
    fontSize: 23,
    weight: .bold,
    chars: "0123456789:-",
    letterSpacing: 0,
    tabularDigits: true
)
print("Generated launcher icon and 3 trimmed BMFonts successfully.")
