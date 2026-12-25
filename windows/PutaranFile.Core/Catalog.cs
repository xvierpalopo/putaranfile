namespace PutaranFile.Core;

/// <summary>What kind of file this is, for choosing conversion targets (same table as the macOS app: only what filee converts with its built-in engines).</summary>
public enum FileClass { Photo, Video, Audio, Pdf, Document, Text, Spreadsheet, Presentation, Archive }

public static class FileClasses
{
    static readonly Dictionary<FileClass, HashSet<string>> Table = new()
    {
        [FileClass.Photo] = new() { "png", "jpg", "jpeg", "webp", "heic", "heif", "avif", "tiff", "tif", "bmp", "gif", "ico" },
        [FileClass.Video] = new() { "mp4", "mov", "mkv", "avi", "webm", "m4v", "flv", "wmv", "mpg", "mpeg", "3gp" },
        [FileClass.Audio] = new() { "mp3", "wav", "flac", "m4a", "aac", "ogg", "opus", "wma", "aiff", "aif", "caf" },
        [FileClass.Pdf] = new() { "pdf" },
        [FileClass.Document] = new() { "docx", "epub" },
        [FileClass.Text] = new() { "txt", "md", "html", "htm" },
        [FileClass.Spreadsheet] = new() { "xls", "xlsx", "ods", "csv", "tsv" },
        [FileClass.Presentation] = new() { "pptx" },
        [FileClass.Archive] = new() { "zip", "tar", "gz", "tgz", "7z", "rar", "bz2", "xz" },
    };

    public static string Ext(string path) => Path.GetExtension(path).TrimStart('.').ToLowerInvariant();

    public static FileClass? Of(string path)
    {
        var e = Ext(path);
        foreach (var (c, set) in Table) if (set.Contains(e)) return c;
        return null;
    }

    /// <summary>Remove BG applies to photos and videos only.</summary>
    public static Media? MediaOf(string path) => Of(path) switch { FileClass.Photo => Media.Photo, FileClass.Video => Media.Video, _ => null };

    public static string Noun(this FileClass c) => c switch
    {
        FileClass.Photo => "foto", FileClass.Video => "video", FileClass.Audio => "audio", FileClass.Pdf => "PDF", FileClass.Document => "dokumen",
        FileClass.Text => "teks", FileClass.Spreadsheet => "tabel", FileClass.Presentation => "presentasi", _ => "arsip",
    };

    /// <summary>Spelling filee uses for a format, so "jpeg" and "jpg" count as the file's own format.</summary>
    public static string Canonical(string ext) => ext.ToLowerInvariant() switch
    {
        "jpeg" => "jpg", "tif" => "tiff", "htm" => "html", "aif" => "aiff", "heif" => "heic", "mpg" => "mpeg", var e => e,
    };

    /// <summary>The file's own format as filee names it, <c>.tar.gz</c> and friends included.</summary>
    public static string Format(string path)
    {
        var n = Path.GetFileName(path).ToLowerInvariant();
        foreach (var (suffix, f) in new[] { (".tar.gz", "tgz"), (".tar.bz2", "tbz2"), (".tar.xz", "txz") }) if (n.EndsWith(suffix)) return f;
        return Canonical(Ext(path));
    }
}

/// <summary>How often each conversion was chosen, per kind of file. Lets the Donut move what you use most onto Side A.</summary>
public sealed class FormatUsage
{
    public Dictionary<string, Dictionary<string, int>> Counts { get; set; } = new();
    public int Count(FileClass c, string target) => Counts.TryGetValue(c.ToString(), out var d) && d.TryGetValue(target, out var n) ? n : 0;
    public void Record(FileClass c, string target)
    {
        if (!Counts.TryGetValue(c.ToString(), out var d)) Counts[c.ToString()] = d = new();
        d[target] = d.GetValueOrDefault(target) + 1;
    }
}

/// <summary>Curated conversions per class: Side A = the ones people reach for most (after the pinned actions), Side B = the rest.
/// Same lists as <c>FormatCatalog</c> in the macOS app; each was run for real against filee 2.5.0 there.</summary>
public static class FormatCatalog
{
    /// <summary>Not a filee format: ffmpeg does it (see <see cref="Compress"/>).</summary>
    public static readonly HashSet<string> FfmpegOnly = new() { "720p" };

    static readonly Dictionary<FileClass, (string[] A, string[] B)> Table = new()
    {
        [FileClass.Photo] = (new[] { "png", "jpg", "webp", "pdf" }, new[] { "avif", "ico", "tiff", "heic", "bmp", "gif" }),
        [FileClass.Video] = (new[] { "mp4", "gif", "mp3", "mov" }, new[] { "webm", "m4a", "mkv", "720p" }),
        [FileClass.Audio] = (new[] { "mp3", "wav", "m4a", "flac" }, new[] { "opus", "aac", "aiff" }),
        [FileClass.Pdf] = (new[] { "png", "jpg", "docx", "txt" }, new[] { "pptx", "xlsx", "tiff", "md", "html", "epub" }),
        [FileClass.Document] = (new[] { "pdf", "txt", "html", "epub" }, new[] { "md", "docx", "png", "jpg" }),
        [FileClass.Text] = (new[] { "pdf", "docx", "html", "txt" }, new[] { "epub", "md" }),
        [FileClass.Spreadsheet] = (new[] { "pdf", "csv", "xlsx", "json" }, new[] { "html", "tsv" }),
        [FileClass.Presentation] = (new[] { "pdf", "png", "jpg", "docx" }, new[] { "md", "html", "txt" }),
        [FileClass.Archive] = (new[] { "folder", "zip", "7z", "tgz" }, new[] { "tar", "tbz2", "txz" }),
    };

    public static string Title(string f) => f switch { "folder" => "Extract", "tgz" => "TAR.GZ", "tbz2" => "TAR.BZ2", "txz" => "TAR.XZ", "720p" => "720p", _ => f.ToUpperInvariant() };

    /// <summary>Targets for a file of class <paramref name="c"/> in format <paramref name="ext"/> (its own format left out), ordered by how often each
    /// was chosen: Side A keeps its size but the most used targets move into it; nothing chosen yet means the curated order.</summary>
    public static (string[] A, string[] B) Targets(FileClass c, string ext, FormatUsage? usage = null)
    {
        usage ??= new FormatUsage();
        var own = FileClasses.Canonical(ext);
        var (ta, tb) = Table[c];
        var a = ta.Where(x => x != own).ToArray();
        var b = tb.Where(x => x != own).ToArray();
        var ranked = a.Concat(b).Select((t, i) => (t, i)).OrderByDescending(x => usage.Count(c, x.t)).ThenBy(x => x.i).Select(x => x.t).ToArray(); // stable
        return (ranked.Take(a.Length).ToArray(), ranked.Skip(a.Length).ToArray());
    }

    public static IEnumerable<(FileClass, string)> All => Table.SelectMany(kv => kv.Value.A.Concat(kv.Value.B).Select(t => (kv.Key, t)));
}

public enum ActionKind { RemoveBg, Convert, Compress, Merge, Zip }

/// <summary>What a Slice runs: Remove BG (photo|video), a conversion (target format, "720p" and "folder" are the odd ones), Kompres, Merge PDF, Kompres ZIP.</summary>
public readonly record struct JobAction(ActionKind Kind, Media? Media = null, string? Target = null)
{
    public static JobAction RemoveBg(Media m) => new(ActionKind.RemoveBg, m);
    public static JobAction Convert(string target) => new(ActionKind.Convert, null, target);
    public static readonly JobAction Compress = new(ActionKind.Compress), Merge = new(ActionKind.Merge), Zip = new(ActionKind.Zip);
}

/// <param name="Symbol">A semantic icon name (the UI maps it to a glyph).</param>
public sealed record Slice(string Id, string Title, string Symbol, JobAction Action, VideoPreset Preset, string? Detail = null);

public static class SlicePlanner
{
    /// <summary>The conversion class a Donut for <paramref name="files"/> offers: the common one, else the first file's. Other files are skipped on submit.</summary>
    public static FileClass? PrimaryClass(IEnumerable<string> files) => files.Select(FileClasses.Of).FirstOrDefault(c => c is not null);

    /// <summary>Both faces for a drag of <paramref name="files"/>. Side A: the pinned actions (Remove BG, Kompres, Merge), then the conversions you use most.
    /// Side B: the other formats. Several kinds of file, or a folder, get what applies to all of them. Both empty = nothing to do, so no Donut.</summary>
    /// <param name="access">Where Remove BG may be offered; null = what the chosen pack allows, its engines assumed installed.</param>
    public static List<Slice> Slices(Side side, IReadOnlyList<string> files, AppSettings s, RemoveBgAccess? access = null)
    {
        var raw = RawSlices(side, files, s, access: access);
        // the user's order and switches only apply to a plain drag of one kind of file (a mixed pick offers what applies to all of it)
        var one = files.Select(FileClasses.Of).Distinct().ToList();
        if (one.Count != 1 || one[0] is not { } cls || s.Layout.IsDefault()) return raw;
        return s.Layout.Apply(raw, cls.CategoryOf());
    }

    /// <summary>The default faces, before the user's <see cref="DonutLayout"/>. <paramref name="allTargets"/>: the Donut editor lists every target, even the one the sample file already is.</summary>
    public static List<Slice> RawSlices(Side side, IReadOnlyList<string> files, AppSettings s, bool allTargets = false, RemoveBgAccess? access = null)
    {
        var bg = access ?? RemoveBgAccess.Tier(s.Profile);
        var classes = files.Select(FileClasses.Of).Where(c => c is not null).Select(c => c!.Value).ToHashSet();
        var kinds = files.Select(FileClasses.MediaOf).Where(m => m is not null).Select(m => m!.Value).ToHashSet();
        var single = classes.Count == 1 && files.All(f => FileClasses.Of(f) is not null);

        Slice Bg(Media m) => new($"bg-{m.ToString().ToLowerInvariant()}", kinds.Count > 1 ? (m == Media.Photo ? "BG Foto" : "BG Video") : "Remove BG",
            m == Media.Photo ? "removebg" : "film", JobAction.RemoveBg(m), s.Video,
            m == Media.Photo ? $"Ketajaman: {s.Edge.Title()}" : $"Format: {s.Video.ShortTitle()}");
        Slice Pin(string id, string title, string sym, JobAction a, string? detail = null) => new(id, title, sym, a, s.Video, detail);
        var pins = new[] { Media.Photo, Media.Video }.Where(m => kinds.Contains(m) && bg.Allows(m)).Select(Bg).ToList();

        var cls = PrimaryClass(files);
        if (!single || cls is null)
        {
            var multi = files.Count > 1 || files.Any(Directory.Exists);
            if (side != Side.A || !multi) return side == Side.A ? pins : new();
            pins.Add(Pin("zip", "Kompres ZIP", "archive", JobAction.Zip, "Semua jadi satu file ZIP"));
            return pins;
        }
        if (side == Side.A)
        {
            if (files.Any(Compress.Supports)) pins.Add(Pin("compress", "Kompres", "compress", JobAction.Compress, $"Tingkat: {s.Compress.Title()}"));
            if (cls == FileClass.Pdf && files.Count > 1) pins.Add(Pin("merge", "Merge", "merge", JobAction.Merge, $"Gabung {files.Count} PDF jadi satu"));
        }
        var first = files.First(f => FileClasses.Of(f) == cls);
        var t = FormatCatalog.Targets(cls.Value, allTargets ? "" : FileClasses.Format(first), s.Usage);
        Slice Conv(string f) => new($"convert-{f}", FormatCatalog.Title(f), SymbolFor(f, cls.Value), JobAction.Convert(f), s.Video);
        return side == Side.A ? pins.Concat(t.A.Select(Conv)).ToList() : t.B.Select(Conv).ToList();
    }

    static string SymbolFor(string f, FileClass c) => f switch
    {
        "mp3" or "wav" or "flac" or "m4a" or "aac" or "ogg" or "opus" or "wma" or "aiff" => "audio",
        "mp4" or "mov" or "webm" or "mkv" or "avi" or "gif" or "720p" => "film",
        "pdf" => "pdf", "folder" => "folder",
        "zip" or "tar" or "7z" or "gz" or "tgz" or "tbz2" or "txz" or "rar" => "archive",
        "csv" or "tsv" or "xlsx" or "ods" or "json" => "table",
        "docx" or "txt" or "md" or "rtf" or "odt" or "epub" or "html" or "pptx" or "odp" => "doc",
        _ => c is FileClass.Photo or FileClass.Pdf ? "photo" : "convert",
    };
}

/// <summary>Donut geometry in device-independent pixels (same numbers as the macOS Donut, so both look alike).</summary>
public static class DonutGeometry
{
    public const double Size = 320;

    /// <summary>Ring radii for a face with <paramref name="count"/> Slices: a lone Slice gets a small ring, six a roomy one.</summary>
    public static (double Inner, double Outer) Radii(int count)
    {
        var t = (Math.Min(Math.Max(count, 1), 6) - 1) / 5.0;
        return (26 + 18 * t, 74 + 48 * t);
    }
}
