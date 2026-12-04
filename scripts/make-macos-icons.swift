// Composes the macOS icon art from the master logo (assets/PutaranFile-icon.png: a 1024 px squircle with transparent corners).
//   swiftc -O scripts/make-macos-icons.swift -o <tmp>/mkicons && <tmp>/mkicons assets/PutaranFile-icon.png assets/macos
// Writes into the output folder (never anywhere else, never deletes):
//   AppIcon-1024.png   the Big Sur grid: the squircle at 824 pt centred in 1024, with the soft drop shadow macOS icons carry
//   logo.png           256 px, the squircle as it is: the sidebar header and the About card (shown at 44 to 64 pt, so 2x to 4x)
// scripts/make-macos-icons.sh runs this and then sips + iconutil for AppIcon.icns.
import AppKit

let a = CommandLine.arguments
guard a.count == 3, let master = NSImage(contentsOfFile: a[1]) else { FileHandle.standardError.write(Data("usage: mkicons <master.png> <out dir>\n".utf8)); exit(2) }
let out = URL(fileURLWithPath: a[2], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int, _ draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)  // 1 pt = 1 px: the file is exactly this big
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let icon = render(1024) { r in
    let body = r.insetBy(dx: 100, dy: 100)  // 824 pt
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35); shadow.shadowBlurRadius = 18; shadow.shadowOffset = NSSize(width: 0, height: -9)
    NSGraphicsContext.saveGraphicsState(); shadow.set()
    master.draw(in: body, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
}
try icon.write(to: out.appendingPathComponent("AppIcon-1024.png"))
let logo = render(256) { r in master.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1) }
try logo.write(to: out.appendingPathComponent("logo.png"))

// the corners of the master must be transparent, or the squircle is not a squircle and the icon would show a square
if let rep = NSBitmapImageRep(data: logo), let c = rep.colorAt(x: 0, y: 0), let m = rep.colorAt(x: 128, y: 128) {
    print("corner alpha \(String(format: "%.2f", c.alphaComponent)) (want 0), centre alpha \(String(format: "%.2f", m.alphaComponent)) (want 1)")
}
print("ok")
