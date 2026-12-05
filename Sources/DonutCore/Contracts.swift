import Foundation

public enum Media: String, Codable, Sendable { case photo, video }

/// Video output preset; raw value = `smart-rembg video --format`.
public enum VideoPreset: String, CaseIterable, Codable, Sendable {
    case hevcAlpha = "hevc-alpha"
    case prores4444
    case mp4Green = "mp4-greenscreen"
    case webmAlpha = "webm-alpha"  // the Windows counterpart of HEVC Alpha; smart-rembg accepts it everywhere, the macOS UI does not offer it

    /// What the Pengaturan picker offers on this OS.
    public static let offered: [VideoPreset] = [.hevcAlpha, .prores4444, .mp4Green]

    public var title: String {
        switch self {
        case .hevcAlpha: "HEVC Alpha (Transparan Ringan)"
        case .prores4444: "ProRes 4444 (Transparan Editing)"
        case .mp4Green: "MP4 H.264 (Green Screen)"
        case .webmAlpha: "WebM VP9 (Transparan Ringan)"
        }
    }
    /// Short name for a Donut Slice or a segmented control.
    public var shortTitle: String {
        switch self {
        case .hevcAlpha: "HEVC Alpha"
        case .prores4444: "ProRes 4444"
        case .mp4Green: "MP4 Green"
        case .webmAlpha: "WebM Alpha"
        }
    }
    public var hint: String {
        switch self {
        case .hevcAlpha: "Transparan dan ringan. Untuk Safari dan Final Cut."
        case .prores4444: "Transparan, kualitas penuh. Untuk Premiere dan After Effects."
        case .mp4Green: "Latar hijau #00FF00, ringan, jalan di semua editor dan player."
        case .webmAlpha: "Transparan dan ringan. Untuk browser, OBS, dan Premiere/After Effects (plugin)."
        }
    }
    public var outputSuffix: String {
        switch self { case .hevcAlpha: "hevc_alpha"; case .prores4444: "prores4444"; case .mp4Green: "greenscreen"; case .webmAlpha: "webm_alpha" }
    }
    public var fileExtension: String { switch self { case .mp4Green: "mp4"; case .webmAlpha: "webm"; default: "mov" } }
}

/// How tight the cut-out hugs the subject; raw value = `smart-rembg --edge-mode`.
public enum EdgeMode: String, CaseIterable, Codable, Sendable {
    case halus, standar, ketat

    public var title: String { rawValue.capitalized }
    public var hint: String {
        switch self {
        case .halus: "Tepi lembut. Untuk rambut dan bulu."
        case .standar: "Seimbang. Cocok untuk kebanyakan foto."
        case .ketat: "Tepi rapat tanpa sisa latar. Untuk produk bertepi tegas."
        }
    }
}

/// How hard Kompres squeezes (Pengaturan). Same word on every kind of file; what it means is per engine (see `Compress`).
public enum CompressLevel: String, CaseIterable, Codable, Sendable {
    case ringan, seimbang, kuat

    public var title: String { rawValue.capitalized }
    public var hint: String {
        switch self {
        case .ringan: "Kualitas tinggi, ukuran turun halus. Nyaris tak terlihat bedanya."
        case .seimbang: "Terbaik untuk sehari-hari: ukuran turun jauh, kualitas tetap enak dilihat."
        case .kuat: "Sekecil mungkin untuk kirim lewat chat atau unggah. Detail halus bisa berkurang."
        }
    }
    /// JPG / WebP / HEIC quality, `filee --quality`.
    public var quality: Int { switch self { case .ringan: 85; case .seimbang: 70; case .kuat: 50 } }
    /// H.264 constant rate factor (higher = smaller).
    public var videoCRF: Int { switch self { case .ringan: 20; case .seimbang: 26; case .kuat: 32 } }
    /// VP9 constant quality (its scale runs higher than x264's for the same look): used when a video becomes WebM at a chosen size.
    public var vp9CRF: Int { switch self { case .ringan: 28; case .seimbang: 33; case .kuat: 38 } }
    public var audioBitrate: String { switch self { case .ringan: "256k"; case .seimbang: "160k"; case .kuat: "96k" } }
    /// PNG palette size; nil = lossless re-encode (the only level that never changes a pixel).
    public var pngColors: Int? { switch self { case .ringan: nil; case .seimbang: 256; case .kuat: 64 } }
}

public enum Action: Equatable, Sendable {
    case removeBG(Media)
    case convert(String)  // target format, run by `filee` ("720p" and "folder" (extract) are the odd ones, see `FormatCatalog`)
    case compress  // Kompres: level from Pengaturan, engine chosen by file type (see `Compress`)
    case merge  // several PDFs into one
    case zip  // a folder or a mixed selection into one ZIP
}

public enum JobState: String, Codable, Sendable { case queued, running, done, failed, cancelled }

/// One NDJSON line of `smart-rembg` (docs/HANDOFF.md §2). `decode` never throws: anything else is not an event.
public enum JobEvent: Equatable, Sendable {
    case start(job: String, input: String)
    case progress(stage: String, pct: Double)
    case done(outputs: [String], elapsedS: Double)
    case error(code: String, message: String)
    case cancelled
    case doctor(ok: Bool, missing: [String])

    private struct Wire: Decodable {
        var event: String
        var job, input, stage, code, message: String?
        var pct, fraction, elapsed_s: Double?
        var outputs, missing: [String]?
        var ok: Bool?
    }

    public static func decode(line: String) -> JobEvent? {
        guard let w = try? JSONDecoder().decode(Wire.self, from: Data(line.utf8)) else { return nil }
        switch w.event {
        case "start": return .start(job: w.job ?? "", input: w.input ?? "")
        // `fraction` (0...1) is what `filee --json` prints on stderr; `pct` (0...100) is smart-rembg's
        case "progress": return (w.pct ?? w.fraction.map { $0 * 100 }).map { .progress(stage: w.stage ?? "convert", pct: min(max($0, 0), 100)) }
        case "done": return .done(outputs: w.outputs ?? [], elapsedS: w.elapsed_s ?? 0)
        case "error": return .error(code: w.code ?? "E_RUNTIME", message: w.message ?? "")
        case "cancelled": return .cancelled
        case "doctor": return .doctor(ok: w.ok ?? false, missing: w.missing ?? [])
        default: return nil
        }
    }
}

/// Splits a byte stream into lines (a line may arrive in several chunks, or several lines in one).
struct LineBuffer {
    private var buf = Data()

    mutating func append(_ chunk: Data) -> [String] {
        buf.append(chunk)
        var lines: [String] = []
        while let nl = buf.firstIndex(of: 0x0A) {
            lines.append(String(decoding: buf[buf.startIndex..<nl], as: UTF8.self).trimmingCharacters(in: .whitespaces))
            buf = Data(buf[buf.index(after: nl)...])
        }
        return lines
    }

    mutating func flush() -> String? {
        defer { buf = Data() }
        return buf.isEmpty ? nil : String(decoding: buf, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
