import Foundation

/// Which program runs a Job.
public enum Engine: Sendable { case rembg, filee, ffmpeg, zip }

public struct ToolMissing: Error, CustomStringConvertible, Sendable {
    public let name: String
    public var description: String { "\(name) belum terpasang. Buka ikon ⊚ di menu bar lalu tekan Siapkan Engine (FFmpeg dipasang lewat Terminal)." }
}

extension Job {
    public var engine: Engine {
        switch action {
        case .removeBG: .rembg
        case .merge: .filee
        case .zip: .zip
        case .convert(let f): FormatCatalog.ffmpegOnly.contains(f) || Compress.resizes(self) ? .ffmpeg : .filee
        case .compress: Compress.usesFFmpeg(input) ? .ffmpeg : .filee
        }
    }
}

/// Kompres. What `filee` 2.5.0 really offers (measured, see docs/HANDOFF.md §4): `--quality` shrinks JPG, WebP and HEIC, but its
/// PDF, video and audio presets have ONE mode and ignore `--quality`, and PNG is lossless only. So: filee for JPG/WebP/HEIC
/// and PDF; ffmpeg (already installed, `filee` uses it too) for PNG, video and audio, where the level means something.
public enum Compress {
    private static let fileeExts: Set<String> = ["jpg", "jpeg", "webp", "heic", "pdf"]
    private static let photoExts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic"]

    /// Kompres makes sense for these (a TIFF, GIF or text file has no "smaller version" worth offering).
    public static func supports(_ url: URL) -> Bool {
        switch FileClass.of(url) {
        case .video, .audio, .pdf: true
        case .photo: photoExts.contains(url.pathExtension.lowercased())
        default: false
        }
    }

    public static func usesFFmpeg(_ url: URL) -> Bool { !fileeExts.contains(url.pathExtension.lowercased()) }

    /// Video targets that ffmpeg makes itself when a size is chosen (`filee` has no size option). GIF, audio and Remove BG keep their own engines.
    public static let sizedTargets: Set<String> = ["mp4", "mov", "mkv", "webm"]

    /// Does this Job change a video's size? Kompres of a video, and a video turned into MP4, MOV, MKV or WebM, with a size other than Asli.
    /// (The fixed "720p" target is not asked here: it always means 720p.)
    public static func resizes(_ job: Job) -> Bool {
        guard job.resolution != .asli, FileClass.of(job.input) == .video else { return false }
        switch job.action {
        case .compress: return true
        case .convert(let f): return sizedTargets.contains(f)
        default: return false
        }
    }

    /// Name of the file the Job produces: exact for ffmpeg and zip, `filee`'s own choice (a guess here) otherwise.
    static func outputName(_ job: Job) -> String {
        let url = job.input, name = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension.lowercased()
        switch job.action {
        case .removeBG: return name
        case .convert(let f):
            if f == "720p" { return name + "_720p.mp4" }
            if f == "folder" { return name }
            return name + (resizes(job) ? "_" + job.resolution.rawValue : "") + "." + f
        case .merge: return name + "_merged.pdf"
        case .zip: return job.inputs.count > 1 ? "Arsip.zip" : (isDirectory(url) ? url.lastPathComponent : name) + ".zip"
        case .compress:
            switch FileClass.of(url) {
            case .video: return name + "_compressed" + (resizes(job) ? "_" + job.resolution.rawValue : "") + ".mp4"
            case .audio: return name + "_compressed." + (ext == "mp3" ? "mp3" : "m4a")
            default: return name + "_compressed." + ext
            }
        }
    }

    static func isDirectory(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

    /// `filee` arguments for the Jobs it runs (convert, merge, JPG/WebP/HEIC/PDF compress). Output goes to `staging`.
    static func fileeArguments(_ job: Job, staging: URL) -> [String] {
        let tail = ["-o", staging.path, "--json"]
        switch job.action {
        case .merge: return ["convert"] + job.inputs.map(\.path) + ["--preset", "merge-pdf"] + tail
        case .compress:
            let preset = job.input.pathExtension.lowercased() == "pdf" ? ["--preset", "compress-pdf"]  // one mode: no --quality
                                                                       : ["--preset", "compress-image", "--quality", String(job.level.quality)]
            return ["convert", job.input.path] + preset + tail
        case .convert(let f): return ["convert", job.input.path, "--to", f] + tail
        default: return []
        }
    }

    /// ffmpeg arguments for PNG / video / audio compress, for the video conversions that pick a size, and for 720p. `-progress pipe:2` puts
    /// machine-readable progress on stderr next to the banner that carries the duration (see `FFmpegProgress`).
    static func ffmpegArguments(_ job: Job, output: URL) -> [String] {
        let l = job.level
        var a = ["-hide_banner", "-nostdin", "-nostats", "-y", "-progress", "pipe:2", "-i", job.input.path]
        if case .convert(let f) = job.action {
            // "720p" is its own target and always 720p; MP4/MOV/MKV/WebM follow the size from Pengaturan (Asli never gets here: that is `filee`)
            a += videoArguments(size: f == "720p" ? .p720 : job.resolution, container: f == "720p" ? "mp4" : f, level: l)
        } else {
            switch FileClass.of(job.input) {
            case .video: a += videoArguments(size: job.resolution, container: "mp4", level: l)  // H.264 in MP4
            case .audio:
                a += ["-vn", "-c:a", output.pathExtension == "mp3" ? "libmp3lame" : "aac", "-b:a", l.audioBitrate]
            default:  // PNG: Ringan re-encodes without losing a pixel; the others reduce the palette (transparency is kept)
                if let n = l.pngColors {
                    a += ["-filter_complex", "split[a][b];[a]palettegen=max_colors=\(n)[p];[b][p]paletteuse=dither=bayer:bayer_scale=3", "-frames:v", "1"]
                } else { a += ["-compression_level", "9", "-pred", "mixed", "-frames:v", "1"] }
            }
        }
        return a + [output.path]
    }

    /// First video stream and the audio if there is one; the size filter (if any); the encoder of the container; the audio rule:
    /// copied as it is, except for WebM (Opus is the only audio it takes) and from 240p down (a small bitrate, so the file really gets small).
    static func videoArguments(size: VideoResolution, container: String, level l: CompressLevel) -> [String] {
        var a = ["-map", "0:v:0", "-map", "0:a?"]
        if let f = size.scaleFilter { a += ["-vf", f] }
        if container == "webm" {
            a += ["-c:v", "libvpx-vp9", "-crf", String(l.vp9CRF), "-b:v", "0", "-row-mt", "1", "-deadline", "good", "-cpu-used", "4", "-pix_fmt", "yuv420p"]
        } else {
            a += ["-c:v", "libx264", "-crf", String(l.videoCRF), "-preset", "fast", "-pix_fmt", "yuv420p"]
        }
        let opus = container == "webm"
        if let rate = size.audioBitrate { a += ["-c:a", opus ? "libopus" : "aac", "-b:a", rate, "-ac", "2"] }
        else if opus { a += ["-c:a", "libopus", "-b:a", "128k"] }
        else { a += ["-c:a", "copy"] }
        if container == "mp4" || container == "mov" { a += ["-movflags", "+faststart"] }  // other containers do not know the option
        return a
    }

    /// Kompres must never hand back something bigger than what you gave it.
    static func noGain(_ job: Job, outputs: [String]) -> String? {
        guard case .compress = job.action else { return nil }
        func size(_ p: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int) ?? 0 }
        let before = size(job.input.path), after = outputs.map(size).reduce(0, +)
        guard before > 0, after >= before else { return nil }
        let f = { (n: Int) in ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
        return "Sudah sekecil ini: hasil tingkat \(job.level.title) (\(f(after))) tidak lebih kecil dari aslinya (\(f(before)))."
    }
}

/// ffmpeg's stderr as progress: the input's `Duration: 00:00:03.00,` line once, then `out_time_us=…` blocks from `-progress`.
/// No duration (an image) means no events, so the Job stays indeterminate. Used by one reader thread only.
public final class FFmpegProgress: @unchecked Sendable {
    private var total = 0.0
    public init() {}

    public func event(_ line: String) -> JobEvent? {
        if total == 0, let r = line.range(of: "Duration: ") {
            let p = line[r.upperBound...].prefix { $0 != "," }.split(separator: ":")
            if p.count == 3, let h = Double(p[0]), let m = Double(p[1]), let s = Double(p[2]) { total = h * 3600 + m * 60 + s }
            return nil
        }
        guard total > 0, line.hasPrefix("out_time_us="), let us = Double(line.dropFirst("out_time_us=".count)) else { return nil }
        return .progress(stage: "compress", pct: min(max(us / 1e6 / total * 100, 0), 99))  // 100 is the Job finishing
    }
}
