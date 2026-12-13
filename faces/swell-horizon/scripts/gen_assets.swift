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

// 1. Generate 60x60 launcher_icon.png (Swell Horizon marine wave + bottom arc + compass accent)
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

    // Pure black AMOLED dial base
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 2, y: 2, width: 56, height: 56))

    // Bottom cyan arc
    ctx.setStrokeColor(CGColor(red: 0.18, green: 0.83, blue: 0.75, alpha: 1))
    ctx.setLineWidth(3.5)
    ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: 30, y: 30), radius: 23.5, startAngle: CGFloat.pi * 1.28, endAngle: CGFloat.pi * 1.72, clockwise: false)
    ctx.strokePath()

    // Sine-wave swell crest across center
    ctx.setStrokeColor(CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1))
    ctx.setLineWidth(3.0)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    for i in 0...28 {
        let t = CGFloat(i) / 28.0
        let x = 13.0 + t * 34.0
        let y = 31.0 + sin(t * CGFloat.pi * 2.0 - 0.5) * 6.5
        if i == 0 {
            ctx.move(to: CGPoint(x: x, y: y))
        } else {
            ctx.addLine(to: CGPoint(x: x, y: y))
        }
    }
    ctx.strokePath()

    // Tiny compass needle diamond at top-center
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 30, y: 49))
    ctx.addLine(to: CGPoint(x: 26, y: 41))
    ctx.addLine(to: CGPoint(x: 30, y: 43))
    ctx.addLine(to: CGPoint(x: 34, y: 41))
    ctx.closePath()
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: drawablesDir.appendingPathComponent("launcher_icon.png"))
}

// 2. Generate AngelCode BMFont (.fnt + .png) compatible with Garmin Connect IQ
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

    cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.fill(CGRect(x: 0, y: 0, width: atlasWidth, height: atlasHeight))

    for g in glyphs {
        let s = String(g.scalar) as NSString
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
// 32px bold tabular lower marine values (1014, 18:04)
try generateBMFont(
    name: "val_32",
    fontSize: 32,
    weight: .bold,
    chars: "0123456789:-",
    letterSpacing: 0,
    tabularDigits: true
)
// 28px bold tabular upper marine values (1.2m 8s, 14/22kt)
try generateBMFont(
    name: "val_28",
    fontSize: 28,
    weight: .bold,
    chars: "0123456789.:/-mskt ",
    letterSpacing: 0,
    tabularDigits: true
)
// 20px bold tide readout (HI 9:30 · 1.6m) & date/air/rain strip
try generateBMFont(
    name: "strip_20",
    fontSize: 20,
    weight: .bold,
    chars: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:·°%-m ",
    letterSpacing: 0,
    tabularDigits: true
)
// 15px bold status, offline age pill (32h), and <=20% low battery %
try generateBMFont(
    name: "badge_15",
    fontSize: 15,
    weight: .bold,
    chars: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789h%- ",
    letterSpacing: 0,
    tabularDigits: true
)
print("Generated Swell Horizon launcher icon and 4 high-legibility BMFonts successfully.")
