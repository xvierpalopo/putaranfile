import Foundation

/// What kind of file this is, for choosing conversion targets. Remove BG uses `MediaKind` (photo/video only).
/// Only extensions `filee` can convert with its built-in engines are listed: .doc .rtf .odt .ppt .odp have no built-in
/// target at all (they need LibreOffice or Pandoc, which are not installed), so they get no Donut instead of dead Slices.
public enum FileClass: String, CaseIterable, Sendable {
    case photo, video, audio, pdf, document, text, spreadsheet, presentation, archive

    /// Word for the Donut caption, e.g. "3 foto".
    public var noun: String {
        switch self {
        case .photo: "foto"; case .video: "video"; case .audio: "audio"; case .pdf: "PDF"; case .document: "dokumen"; case .text: "teks"
        case .spreadsheet: "tabel"; case .presentation: "presentasi"; case .archive: "arsip"
        }
    }

    private static let table: [FileClass: Set<String>] = [
        .photo: ["png", "jpg", "jpeg", "webp", "heic", "heif", "avif", "tiff", "tif", "bmp", "gif", "ico"],
        .video: ["mp4", "mov", "mkv", "avi", "webm", "m4v", "flv", "wmv", "mpg", "mpeg", "3gp"],
        .audio: ["mp3", "wav", "flac", "m4a", "aac", "ogg", "opus", "wma", "aiff", "aif", "caf"],
        .pdf: ["pdf"],
        .document: ["docx", "epub"],
        .text: ["txt", "md", "html", "htm"],
        .spreadsheet: ["xls", "xlsx", "ods", "csv", "tsv"],
        .presentation: ["pptx"],
        .archive: ["zip", "tar", "gz", "tgz", "7z", "rar", "bz2", "xz"],
    ]

    public static func of(_ url: URL) -> FileClass? {
        let e = url.pathExtension.lowercased()
        return allCases.first { table[$0]!.contains(e) }
    }

    /// Spelling `filee` uses for a format, so "jpeg" and "jpg" count as the file's own format.
    public static func canonical(_ ext: String) -> String {
        let e = ext.lowercased()
        return ["jpeg": "jpg", "tif": "tiff", "htm": "html", "aif": "aiff", "heif": "heic", "mpg": "mpeg"][e] ?? e
    }

    /// The file's own format as `filee` names it, `.tar.gz` and friends included (their extension alone is just "gz").
    public static func format(of url: URL) -> String {
        let n = url.lastPathComponent.lowercased()
        for (suffix, f) in [(".tar.gz", "tgz"), (".tar.bz2", "tbz2"), (".tar.xz", "txz")] where n.hasSuffix(suffix) { return f }
        return canonical(url.pathExtension)
    }
}

/// How often each conversion was chosen, per kind of file (UserDefaults, see `AppSettings`). Lets the Donut move what you
/// use most onto Side A.
public struct FormatUsage: Equatable, Sendable {
    public private(set) var counts: [String: [String: Int]]  // FileClass.rawValue -> target -> times chosen

    public init(counts: [String: [String: Int]] = [:]) { self.counts = counts }

    public func count(_ c: FileClass, _ target: String) -> Int { counts[c.rawValue]?[target] ?? 0 }
    public mutating func record(_ c: FileClass, _ target: String) { counts[c.rawValue, default: [:]][target, default: 0] += 1 }
}

/// Curated, per file class: the conversions people reach for most (Side A, after the pinned actions Remove BG, Kompres…)
/// and the rest (Side B). Every entry below was run for real against `filee` 2.5.0 (FileeIntegrationTests, PUTARANFILE_SWEEP=1).
/// shortcut: a fixed shortlist instead of asking `filee formats <ext>` on every drag (an extra process start while the
/// Donut opens). The integration tests check every entry against the real CLI, so a stale list fails loudly.
/// Only built-in targets: formats that need an optional engine (pandoc, LibreOffice: rtf, odt, odp…) are left out.
public enum FormatCatalog {
    /// Not a `filee` format: handled by ffmpeg (`Compress`) and by `Job.engine`.
    public static let ffmpegOnly: Set<String> = ["720p"]

    private static let table: [FileClass: (a: [String], b: [String])] = [
        .photo: (["png", "jpg", "webp", "pdf"], ["avif", "ico", "tiff", "heic", "bmp", "gif"]),
        .video: (["mp4", "gif", "mp3", "mov"], ["webm", "m4a", "mkv", "720p"]),
        .audio: (["mp3", "wav", "m4a", "flac"], ["opus", "aac", "aiff"]),  // no ogg: this ffmpeg has no Vorbis encoder (found by the sweep)
        .pdf: (["png", "jpg", "docx", "txt"], ["pptx", "xlsx", "tiff", "md", "html", "epub"]),
        .document: (["pdf", "txt", "html", "epub"], ["md", "docx", "png", "jpg"]),
        .text: (["pdf", "docx", "html", "txt"], ["epub", "md"]),
        .spreadsheet: (["pdf", "csv", "xlsx", "json"], ["html", "tsv"]),
        .presentation: (["pdf", "png", "jpg", "docx"], ["md", "html", "txt"]),
        .archive: (["folder", "zip", "7z", "tgz"], ["tar", "tbz2", "txz"]),
    ]

    /// Label of a target on a Slice ("folder" is Extract: it unpacks an archive).
    public static func title(_ f: String) -> String {
        ["folder": "Extract", "tgz": "TAR.GZ", "tbz2": "TAR.BZ2", "txz": "TAR.XZ", "720p": "720p"][f] ?? f.uppercased()
    }

    /// The targets for a file of class `c` in format `ext` (its own format left out), ordered by how often each was chosen:
    /// Side A keeps its size but the most used targets move into it; nothing chosen yet means the curated order.
    public static func targets(for c: FileClass, ext: String, usage: FormatUsage = FormatUsage()) -> (a: [String], b: [String]) {
        let own = FileClass.canonical(ext), t = table[c]!
        let a = t.a.filter { $0 != own }, b = t.b.filter { $0 != own }
        let ranked = (a + b).enumerated().sorted {
            let (l, r) = (usage.count(c, $0.element), usage.count(c, $1.element))
            return l != r ? l > r : $0.offset < $1.offset  // stable: ties keep the curated order
        }.map(\.element)
        return (Array(ranked.prefix(a.count)), Array(ranked.dropFirst(a.count)))
    }

    /// Every (class, target) pair, for the integration test.
    public static var all: [(FileClass, String)] { FileClass.allCases.flatMap { c in (table[c]!.a + table[c]!.b).map { (c, $0) } } }
}
