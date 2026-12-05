import CoreGraphics
import Foundation

/// Damped spring on one scalar (response = seconds per cycle, like SwiftUI's `.spring(response:dampingFraction:)`).
/// One clock drives both the SwiftUI content and the Metal shader, so they never drift apart.
public struct Spring: Equatable, Sendable {
    public var value: Double
    public var velocity: Double = 0
    public var target: Double
    public var response = 0.35
    public var damping = 0.72

    public init(value: Double, target: Double) { self.value = value; self.target = target }

    public var isSettled: Bool { abs(value - target) < 0.0005 && abs(velocity) < 0.005 }

    public mutating func step(_ dt: Double) {
        let w = 2 * Double.pi / response
        var left = min(max(dt, 0), 0.1)  // a stalled frame must not blow the integrator up
        while left > 0 {
            let h = min(left, 1.0 / 240)
            velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * h
            value += velocity * h
            left -= h
        }
        if isSettled { value = target; velocity = 0 }
    }
}

public enum Side: Int, Sendable { case a = 0, b = 1 }

/// Points; the Metal shader, the blur mask and the hit test must agree on these (the shader receives them as uniforms).
public enum DonutGeometry {
    /// The (transparent) panel. The ring sits in its middle; the caption under it needs room, hence no more than 122 of outer radius.
    public static let size = 320.0

    /// Ring radii for a face with `count` Slices: a lone Slice gets a small ring, six a roomy one.
    public static func radii(count: Int) -> (inner: Double, outer: Double) {
        let t = Double(min(max(count, 1), 6) - 1) / 5
        return (26 + 18 * t, 74 + 48 * t)
    }
}

/// The rounded Slice outline, the same distance field as the shader's `slice_sdf` (used for the blur mask).
public enum SliceShape {
    public static let gap = 2.0, corner = 9.0, inset = 1.5

    /// Signed distance in points (negative inside) from `p` (relative to the Donut centre, y up) to the Slice that contains it.
    public static func distance(x: Double, y: Double, count n: Int, inner: Double, outer: Double) -> Double {
        let r = hypot(x, y)
        var theta = atan2(x, y)  // 0 at the top, clockwise
        if theta < 0 { theta += 2 * .pi }
        let sector = 2 * Double.pi / Double(n)
        let idx = Int(((theta + sector / 2) / sector).rounded(.down)) % n
        var delta = theta - Double(idx) * sector
        if delta > .pi { delta -= 2 * .pi }
        let edgeT = n == 1 ? 1.0e3 : r * sin(sector / 2 - abs(delta)) - gap
        let edgeR = min(r - inner - inset, outer - inset - r)
        let qx = corner - edgeT, qy = corner - edgeR
        return min(max(qx, qy), 0) + hypot(max(qx, 0), max(qy, 0)) - corner
    }
}

/// What the Donut is doing, without any AppKit. The render loop may run only while `needsFrames` is true:
/// hidden and settled means no display link, no draw calls, 0% CPU/GPU.
public struct DonutState: Equatable, Sendable {
    public private(set) var isVisible = false
    public private(set) var side = Side.a
    public private(set) var media: Media?
    public private(set) var fileCount = 0
    public private(set) var hover: Int?
    public fileprivate(set) var hoverT = Spring(value: 0, target: 0)  // 0 -> 1 each time the hovered slice changes
    public fileprivate(set) var appear = Spring(value: 0, target: 0)
    public fileprivate(set) var flip = Spring(value: 0, target: 0)  // 0 = side A, 1 = side B
    private var flipCooldown = 0.0
    public var flipCooldownLeft: Double { flipCooldown }

    public init() {}

    public var appearValue: Double { appear.value }
    public var flipValue: Double { flip.value }
    /// The window must stay on screen while it is shown or still animating out.
    public var panelOnScreen: Bool { isVisible || !appear.isSettled }
    public var needsFrames: Bool { !appear.isSettled || !flip.isSettled || !hoverT.isSettled }

    /// `side`: the face it opens on (Pengaturan > Sisi awal). It starts there already turned, so there is no flip to watch.
    public mutating func show(media: Media?, fileCount: Int, side start: Side = .a) {
        isVisible = true; self.media = media; self.fileCount = fileCount
        side = start; hover = nil; hoverT = Spring(value: 0, target: 0); flipCooldown = 0
        flip = Spring(value: Double(start.rawValue), target: Double(start.rawValue))
        appear.target = 1
    }

    /// The mouse-up that ends a drag hides the Donut before the drop is delivered; a drop that lands calls this to undo it.
    public mutating func cancelHide() { if !isVisible && panelOnScreen { isVisible = true; appear.target = 1 } }

    public mutating func hide() { isVisible = false; hover = nil; hoverT = Spring(value: 0, target: 0); appear.target = 0 }

    public mutating func setHover(_ i: Int?) {
        guard i != hover else { return }
        hover = i
        hoverT = Spring(value: i == nil ? hoverT.value : 0, target: i == nil ? 0 : 1)
    }

    /// Reduce Motion: jump to the end of every animation (no spring, no turn).
    public mutating func settleNow() {
        for kp in [\DonutState.appear, \DonutState.flip, \DonutState.hoverT] { self[keyPath: kp].value = self[keyPath: kp].target; self[keyPath: kp].velocity = 0 }
    }

    public mutating func flipSide() {
        guard isVisible else { return }
        side = side == .a ? .b : .a
        hover = nil; hoverT = Spring(value: 0, target: 0); flipCooldown = 0.4
        flip.target = Double(side.rawValue)
    }

    /// Scroll wheel / trackpad: momentum events arrive in bursts, so one flip per 0.4 s at most.
    public mutating func scroll(_ dy: Double) {
        if abs(dy) > 2, flipCooldown <= 0 { flipSide() }
    }

    public mutating func step(_ dt: Double) {
        appear.step(dt); flip.step(dt); hoverT.step(dt)
        flipCooldown = max(0, flipCooldown - dt)
    }
}

public struct Slice: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String  // SF Symbol
    public let action: Action
    public let preset: VideoPreset
    public let enabled: Bool
    public var detail: String? = nil  // what hovering it says under the ring, e.g. "Tingkat: Seimbang"
}

public enum SlicePlanner {
    /// The conversion class a Donut for `files` offers: the common one, else the first file's. Other files are skipped on submit.
    public static func primaryClass(of files: [URL]) -> FileClass? { files.compactMap(FileClass.of).first }

    /// Both faces for a drag of `files`. Side A: the pinned actions (Remove BG, Kompres, Merge), then the conversions you use most.
    /// Side B: the other formats. Several kinds of file, or a folder, get what applies to all of them: Remove BG for the
    /// photos and videos in it, and one ZIP. Both empty = nothing this app can do with these files, so no Donut.
    /// `access`: where Remove BG may be offered (the chosen pack AND an installed engine, see `RemoveBGAccess`); nil = what the pack alone permits.
    public static func slices(side: Side, files: [URL], settings: AppSettings, access: RemoveBGAccess? = nil) -> [Slice] {
        let raw = rawSlices(side: side, files: files, settings: settings, access: access)
        // the user's order and switches only apply to a plain drag of one kind of file (a mixed pick offers what applies to all of it)
        let classes = Set(files.compactMap(FileClass.of))
        guard classes.count == 1, files.allSatisfy({ FileClass.of($0) != nil }), let cls = classes.first, !settings.layout.isDefault else { return raw }
        return settings.layout.apply(raw, in: DonutCategory.of(cls))
    }

    /// The default faces, before the user's `DonutLayout`. `allTargets`: the Donut editor lists every target, even the one the sample file already is.
    public static func rawSlices(side: Side, files: [URL], settings: AppSettings, allTargets: Bool = false, access: RemoveBGAccess? = nil) -> [Slice] {
        let access = access ?? .tier(settings.profile)
        let classes = Set(files.compactMap(FileClass.of)), kinds = Set(files.compactMap(MediaKind.of))
        let single = classes.count == 1 && files.allSatisfy { FileClass.of($0) != nil }

        func bg(_ m: Media) -> Slice {
            Slice(id: "bg-\(m.rawValue)", title: kinds.count > 1 ? (m == .photo ? "BG Foto" : "BG Video") : "Remove BG",
                  symbol: m == .photo ? "person.crop.square" : "film", action: .removeBG(m), preset: settings.video, enabled: true,
                  detail: m == .photo ? "Ketajaman: \(settings.edge.title)" : "Format: \(settings.video.shortTitle)")
        }
        func pinned(_ id: String, _ title: String, _ symbol: String, _ a: Action, _ detail: String? = nil) -> Slice {
            Slice(id: id, title: title, symbol: symbol, action: a, preset: settings.video, enabled: true, detail: detail)
        }
        var pins = [Media.photo, .video].filter(kinds.contains).filter(access.allows).map(bg)  // a pack without that engine shows no Remove BG for that kind

        guard single, let cls = primaryClass(of: files) else {
            let multi = files.count > 1 || files.contains(where: Compress.isDirectory)
            guard side == .a, multi else { return side == .a ? pins : [] }
            return pins + [pinned("zip", "Kompres ZIP", "doc.zipper", .zip, "Semua jadi satu file ZIP")]
        }
        if side == .a {
            if files.contains(where: Compress.supports) {
                // a video also says the size it will end up at (Pengaturan > Umum), so a 144p setting is never a surprise
                let size = cls == .video && settings.videoResolution != .asli ? " · \(settings.videoResolution.shortTitle)" : ""
                pins.append(pinned("compress", "Kompres", "arrow.down.right.and.arrow.up.left", .compress, "Tingkat: \(settings.compress.title)\(size)"))
            }
            if cls == .pdf && files.count > 1 { pins.append(pinned("merge", "Merge", "rectangle.stack", .merge, "Gabung \(files.count) PDF jadi satu")) }
        }
        let first = files.first { FileClass.of($0) == cls }!
        let t = FormatCatalog.targets(for: cls, ext: allTargets ? "" : FileClass.format(of: first), usage: settings.usage)
        func conv(_ f: String) -> Slice {
            let sized = cls == .video && settings.videoResolution != .asli && Compress.sizedTargets.contains(f)
            return Slice(id: "convert-\(f)", title: FormatCatalog.title(f), symbol: symbol(for: f, in: cls), action: .convert(f), preset: settings.video, enabled: true,
                         detail: sized ? "Ukuran: \(settings.videoResolution.shortTitle)" : nil)
        }
        return side == .a ? pins + t.a.map(conv) : t.b.map(conv)
    }

    private static func symbol(for f: String, in c: FileClass) -> String {
        switch f {
        case "mp3", "wav", "flac", "m4a", "aac", "ogg", "opus", "wma", "aiff": return "waveform"
        case "mp4", "mov", "webm", "mkv", "avi", "gif", "720p": return "film"
        case "pdf": return "doc.richtext"
        case "folder": return "folder"
        case "zip", "tar", "7z", "gz", "tgz", "tbz2", "txz", "rar": return "archivebox"
        case "csv", "tsv", "xlsx", "ods", "json": return "tablecells"
        case "docx", "txt", "md", "rtf", "odt", "epub", "html", "pptx", "odp": return "doc.text"
        default: return c == .photo || c == .pdf ? "photo" : "arrow.triangle.2.circlepath"
        }
    }

    /// Slice under `point` (view coordinates, y up). Slice i is centred at i * 2π/count clockwise from the top.
    public static func hit(point: CGPoint, center: CGPoint, inner: Double, outer: Double, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let dx = Double(point.x - center.x), dy = Double(point.y - center.y)
        let r = hypot(dx, dy)
        guard r >= inner, r <= outer else { return nil }
        let sector = 2 * Double.pi / Double(count)
        var theta = atan2(dx, dy)  // 0 at the top, clockwise positive
        if theta < 0 { theta += 2 * .pi }
        return Int((theta + sector / 2) / sector) % count
    }
}
