// Regenerates every platform app icon from the original logo artwork.
//
// The source artwork (tool/app_icon_source.png, 1024x1024) keeps most of the
// frame empty: the clock-hand/orange-sweep motif sits in the right ~40% on a
// subtle paper texture, so at Dock/home-screen sizes the icon reads as a
// blank white tile. This script alpha-keys the motif off that texture, then
// re-frames it centered and scaled to fill the icon square (84% of the
// canvas; 68% for web maskable icons, whose safe zone is circular).
//
// macOS and Windows do not mask app icons, so their artwork carries the
// shape itself: an Apple-template rounded body (81% of the canvas, corner
// radius 22.5% of the body) on transparency for macOS, and a full-canvas
// rounded body with transparent corners for the Windows .ico. iOS, Android
// and web icons stay full-bleed squares because those systems mask them.
//
// Usage: swift tool/generate_app_icons.swift [source.png] [repoRoot]
// Defaults: tool/app_icon_source.png and the current directory.
//
// Output sizes are taken from the icon files already in the repo
// (macOS/iOS AppIcon.appiconset, Android mipmap-*, web icons, Linux icon),
// so adding a size later only means adding the file there first.
// Windows app_icon.ico is repacked (16/32/64/128/256, PNG-compressed).

import AppKit
import Foundation

let args = CommandLine.arguments
let root = args.count > 2 ? args[2] : FileManager.default.currentDirectoryPath
let sourcePath = args.count > 1 ? args[1] : "\(root)/tool/app_icon_source.png"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

// MARK: - Load source pixels (rows are top-first, RGBA, opaque)

guard let srcImage = NSImage(contentsOfFile: sourcePath),
      let srcCG = srcImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
else { fail("cannot load \(sourcePath)") }

let W = srcCG.width, H = srcCG.height
var pixels = [UInt8](repeating: 0, count: W * H * 4)
guard let ctx = CGContext(
    data: &pixels, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fail("cannot create bitmap context") }
ctx.interpolationQuality = .high
ctx.draw(srcCG, in: CGRect(x: 0, y: 0, width: W, height: H))

func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int) {
    let i = (y * W + x) * 4
    return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
}

// Background = average of the four corner patches.
var bgSum = (0, 0, 0), bgCount = 0
for cx in [8, W - 24] {
    for cy in [8, H - 24] {
        for dy in 0..<16 {
            for dx in 0..<16 {
                let p = pixel(cx + dx, cy + dy)
                bgSum.0 += p.0; bgSum.1 += p.1; bgSum.2 += p.2; bgCount += 1
            }
        }
    }
}
let bg = (bgSum.0 / bgCount, bgSum.1 / bgCount, bgSum.2 / bgCount)
print("source \(W)x\(H), background rgb\(bg)")

// MARK: - Bounding box of the motif (background texture stays below 30)

var minX = W, maxX = 0, minY = H, maxY = 0
for y in 0..<H {
    for x in 0..<W {
        let p = pixel(x, y)
        if abs(p.0 - bg.0) + abs(p.1 - bg.1) + abs(p.2 - bg.2) > 30 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}
let motifW = maxX - minX + 1, motifH = maxY - minY + 1
print("motif bbox x \(minX)..\(maxX), y \(minY)..\(maxY) (\(motifW)x\(motifH))")

// MARK: - Alpha-keyed motif crop (premultiplied), so the paper texture and
// the crop rectangle disappear into a flat background when composited.

let cropW = motifW, cropH = motifH
var crop = [UInt8](repeating: 0, count: cropW * cropH * 4)
for y in 0..<cropH {
    for x in 0..<cropW {
        let p = pixel(minX + x, minY + y)
        let d = abs(p.0 - bg.0) + abs(p.1 - bg.1) + abs(p.2 - bg.2)
        let alpha = min(1.0, max(0.0, Double(d - 15) / 35.0))
        let o = (y * cropW + x) * 4
        crop[o] = UInt8(Double(p.0) * alpha)
        crop[o + 1] = UInt8(Double(p.1) * alpha)
        crop[o + 2] = UInt8(Double(p.2) * alpha)
        crop[o + 3] = UInt8(alpha * 255.0)
    }
}
guard let cropProvider = CGDataProvider(
    data: NSData(bytes: &crop, length: crop.count)) else { fail("no provider") }
guard let motifCG = CGImage(
    width: cropW, height: cropH, bitsPerComponent: 8, bitsPerPixel: 32,
    bytesPerRow: cropW * 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
    provider: cropProvider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
else { fail("cannot create motif image") }

// MARK: - Icon rendering

/// Renders the motif centered at `size` px.
/// `fit` is the fraction of the canvas the motif's longer side occupies.
/// When `inset`/`radius` are given, the background is drawn only inside a
/// rounded body (inset fraction of the canvas, corner radius as a fraction
/// of the body) and the margins stay transparent.
func renderIcon(size: Int, fit: Double, inset: Double? = nil, radius: Double? = nil) -> CGImage {
    let rounded = inset != nil
    var out = [UInt8](repeating: 0, count: size * size * 4)
    if !rounded {
        for i in stride(from: 0, to: out.count, by: 4) {
            out[i] = UInt8(bg.0); out[i + 1] = UInt8(bg.1); out[i + 2] = UInt8(bg.2); out[i + 3] = 255
        }
    }
    guard let c = CGContext(
        data: &out, width: size, height: size, bitsPerComponent: 8,
        bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("cannot create output context") }
    if rounded {
        let insetPx = Double(size) * inset!
        let body = CGRect(
            x: insetPx, y: insetPx,
            width: Double(size) - 2 * insetPx, height: Double(size) - 2 * insetPx)
        let r = body.width * radius!
        let clipPath = CGPath(
            roundedRect: body, cornerWidth: r, cornerHeight: r, transform: nil)
        c.addPath(clipPath)
        c.clip()
        c.setFillColor(red: CGFloat(bg.0) / 255, green: CGFloat(bg.1) / 255,
                       blue: CGFloat(bg.2) / 255, alpha: 1)
        c.fill(body)
    }
    let box = Double(size) * fit
    let scale = min(box / Double(cropW), box / Double(cropH))
    let destW = Double(cropW) * scale, destH = Double(cropH) * scale
    let dest = CGRect(
        x: (Double(size) - destW) / 2, y: (Double(size) - destH) / 2,
        width: destW, height: destH)
    c.draw(motifCG, in: dest)
    guard let img = c.makeImage() else { fail("cannot render \(size)px icon") }
    return img
}

func pngData(size: Int, fit: Double, inset: Double? = nil, radius: Double? = nil) -> Data {
    let cg = renderIcon(size: size, fit: fit, inset: inset, radius: radius)
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fail("cannot encode \(size)px PNG")
    }
    return data
}

func pixelSize(of imagePath: String) -> Int? {
    guard let img = NSImage(contentsOfFile: imagePath),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return nil }
    return cg.width
}

// MARK: - Rewrite every existing PNG icon at its current size

let fm = FileManager.default
let iconDirs = [
    "macos/Runner/Assets.xcassets/AppIcon.appiconset",
    "ios/Runner/Assets.xcassets/AppIcon.appiconset",
    "android/app/src/main/res/mipmap-mdpi",
    "android/app/src/main/res/mipmap-hdpi",
    "android/app/src/main/res/mipmap-xhdpi",
    "android/app/src/main/res/mipmap-xxhdpi",
    "android/app/src/main/res/mipmap-xxxhdpi",
    "web/icons",
]
var updated = 0
for dir in iconDirs {
    let dirPath = "\(root)/\(dir)"
    guard let files = try? fm.contentsOfDirectory(atPath: dirPath) else {
        print("skip (missing): \(dir)")
        continue
    }
    for file in files.sorted() where file.hasSuffix(".png") {
        let path = "\(dirPath)/\(file)"
        guard let size = pixelSize(of: path) else { continue }
        let data: Data
        if dir.hasPrefix("macos/") {
            // Apple template: body 81% of canvas, motif 80% of body.
            data = pngData(size: size, fit: 0.81 * 0.80, inset: 0.095, radius: 0.225)
            print("updated \(dir)/\(file) (\(size)px, rounded macOS body)")
        } else {
            let fit = file.contains("maskable") ? 0.68 : 0.84
            data = pngData(size: size, fit: fit)
            print("updated \(dir)/\(file) (\(size)px, fit \(fit))")
        }
        try! data.write(to: URL(fileURLWithPath: path))
        updated += 1
    }
}
// Single-file icons
let singleIcons = ["web/favicon.png", "linux/runner/app_icon.png"]
for rel in singleIcons {
    let path = "\(root)/\(rel)"
    guard let size = pixelSize(of: path) else { continue }
    try! pngData(size: size, fit: 0.84).write(to: URL(fileURLWithPath: path))
    print("updated \(rel) (\(size)px)")
    updated += 1
}

// MARK: - Windows .ico (PNG-compressed entries)

let icoSizes = [16, 32, 64, 128, 256]
// Windows does not mask either: full-canvas body, transparent rounded corners.
let pngs = icoSizes.map { pngData(size: $0, fit: 0.84, inset: 0, radius: 0.20) }
var ico = Data()
func appendLE16(_ v: UInt16) { var x = v; ico.append(Data(bytes: &x, count: 2)) }
func appendLE32(_ v: UInt32) { var x = v; ico.append(Data(bytes: &x, count: 4)) }
appendLE16(0); appendLE16(1); appendLE16(UInt16(icoSizes.count))
var offset = 6 + 16 * icoSizes.count
for (i, size) in icoSizes.enumerated() {
    ico.append(UInt8(size == 256 ? 0 : size))
    ico.append(UInt8(size == 256 ? 0 : size))
    ico.append(0); ico.append(0)
    appendLE16(1); appendLE16(32)
    appendLE32(UInt32(pngs[i].count))
    appendLE32(UInt32(offset))
    offset += pngs[i].count
}
for p in pngs { ico.append(p) }
try! ico.write(to: URL(fileURLWithPath: "\(root)/windows/runner/resources/app_icon.ico"))
print("updated windows/runner/resources/app_icon.ico (\(ico.count) bytes)")

print("done: \(updated) PNG icons + ico regenerated from \(sourcePath)")
