// Regenerates every platform app icon from the original logo artwork.
//
// The source artwork (tool/app_icon_source.png, 1024x1024) is composed
// around its canvas centre: the clock pivot (dot) sits at (50%, 50%), the
// black hand points straight up from it, and the orange sweep occupies
// only the right of the hand. That exact placement is what the phone
// home-screen icon shows, so it must be preserved verbatim on every
// platform. Never crop to the motif and re-centre it: the motif's
// bounding box is right-of-centre by design, and centring that box
// shifts the pivot left/down (the Dock/web "logo kaymış" bug).
//
// Instead, map the whole source square onto each platform's icon body:
//   - iOS, Android, web (incl. maskable), Linux, favicon: full-bleed
//     square; those systems mask the corners. Maskable needs no shrink:
//     measured strong motif pixels stay within radius 0.39 of the centre,
//     inside the 80%-diameter safe circle (radius 0.40), so a full-bleed
//     maskable icon keeps the phone look under any launcher mask.
//   - macOS does not mask: Apple-template rounded body (81% of the
//     canvas, corner radius 22.5% of the body) on transparency, with the
//     source mapped onto the body so the pivot lands at the body's centre.
//   - Windows does not mask either: full-canvas rounded body (radius 20%
//     of the canvas) with transparent corners, source mapped onto it.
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

// MARK: - Load source artwork

guard let srcImage = NSImage(contentsOfFile: sourcePath),
      let srcCG = srcImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
else { fail("cannot load \(sourcePath)") }
print("source \(srcCG.width)x\(srcCG.height)")

// MARK: - Icon rendering

/// Renders the full source artwork at `size` px, mapped onto the icon body.
/// `inset` is the transparent margin as a fraction of the canvas (0 =
/// full-bleed body). When `radius` is given (as a fraction of the body),
/// the artwork is clipped to a rounded rect so the margin/corners stay
/// transparent; pass nil for platforms that mask the icon themselves.
func renderIcon(size: Int, inset: Double = 0, radius: Double? = nil) -> CGImage {
    var out = [UInt8](repeating: 0, count: size * size * 4)
    guard let c = CGContext(
        data: &out, width: size, height: size, bitsPerComponent: 8,
        bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("cannot create output context") }
    c.interpolationQuality = .high
    let insetPx = Double(size) * inset
    let body = CGRect(
        x: insetPx, y: insetPx,
        width: Double(size) - 2 * insetPx, height: Double(size) - 2 * insetPx)
    if let radius {
        let r = body.width * radius
        c.addPath(CGPath(
            roundedRect: body, cornerWidth: r, cornerHeight: r, transform: nil))
        c.clip()
    }
    c.draw(srcCG, in: body)
    guard let img = c.makeImage() else { fail("cannot render \(size)px icon") }
    return img
}

func pngData(size: Int, inset: Double = 0, radius: Double? = nil) -> Data {
    let cg = renderIcon(size: size, inset: inset, radius: radius)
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
            // Apple template: body 81% of canvas, source mapped onto the body.
            data = pngData(size: size, inset: 0.095, radius: 0.225)
            print("updated \(dir)/\(file) (\(size)px, rounded macOS body)")
        } else {
            // Full-bleed: preserves the source placement exactly (phone look).
            data = pngData(size: size)
            print("updated \(dir)/\(file) (\(size)px, full-bleed)")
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
    try! pngData(size: size).write(to: URL(fileURLWithPath: path))
    print("updated \(rel) (\(size)px)")
    updated += 1
}

// MARK: - Windows .ico (PNG-compressed entries)

let icoSizes = [16, 32, 64, 128, 256]
// Windows does not mask: full-canvas body, transparent rounded corners.
let pngs = icoSizes.map { pngData(size: $0, inset: 0, radius: 0.20) }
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
