using System.Globalization;

namespace PutaranFile.Core;

/// <summary>Which program runs a Job.</summary>
public enum Engine { Rembg, Filee, Ffmpeg, Zip }

/// <summary>Kompres. What filee 2.5.0 really offers (measured on macOS, same CLI): <c>--quality</c> shrinks JPG, WebP and HEIC, but its PDF, video and audio presets
/// have ONE mode and ignore it, and PNG is lossless only. So: filee for JPG/WebP/HEIC and PDF; ffmpeg for PNG, video and audio, where the level means something.</summary>
public static class Compress
{
    static readonly HashSet<string> FileeExts = new() { "jpg", "jpeg", "webp", "heic", "pdf" };
    static readonly HashSet<string> PhotoExts = new() { "png", "jpg", "jpeg", "webp", "heic" };

    /// <summary>A TIFF, GIF or text file has no "smaller version" worth offering.</summary>
    public static bool Supports(string path) => FileClasses.Of(path) switch
    {
        FileClass.Video or FileClass.Audio or FileClass.Pdf => true,
        FileClass.Photo => PhotoExts.Contains(FileClasses.Ext(path)),
        _ => false,
    };

    public static bool UsesFfmpeg(string path) => !FileeExts.Contains(FileClasses.Ext(path));

    public static Engine EngineOf(Job job) => job.Action.Kind switch
    {
        ActionKind.RemoveBg => Engine.Rembg,
        ActionKind.Merge => Engine.Filee,
        ActionKind.Zip => Engine.Zip,
        ActionKind.Convert => FormatCatalog.FfmpegOnly.Contains(job.Action.Target!) ? Engine.Ffmpeg : Engine.Filee,
        _ => UsesFfmpeg(job.Input) ? Engine.Ffmpeg : Engine.Filee,
    };

    /// <summary>Name of the file the Job produces: exact for ffmpeg and zip, filee's own choice (a guess here) otherwise.</summary>
    public static string OutputName(Job job)
    {
        var name = Path.GetFileNameWithoutExtension(job.Input);
        var ext = FileClasses.Ext(job.Input);
        switch (job.Action.Kind)
        {
            case ActionKind.RemoveBg: return name;
            case ActionKind.Convert: { var f = job.Action.Target!; return f == "720p" ? name + "_720p.mp4" : f == "folder" ? name : name + "." + f; }
            case ActionKind.Merge: return name + "_merged.pdf";
            case ActionKind.Zip: return job.Inputs.Count > 1 ? "Arsip.zip" : (Directory.Exists(job.Input) ? Path.GetFileName(job.Input.TrimEnd('\\', '/')) : name) + ".zip";
            default:
                return FileClasses.Of(job.Input) switch
                {
                    FileClass.Video => name + "_compressed.mp4",
                    FileClass.Audio => name + "_compressed." + (ext == "mp3" ? "mp3" : "m4a"),
                    _ => name + "_compressed." + ext,
                };
        }
    }

    /// <summary>filee arguments for the Jobs it runs (convert, merge, JPG/WebP/HEIC/PDF compress). Output goes to <paramref name="staging"/>.</summary>
    public static List<string> FileeArguments(Job job, string staging)
    {
        var tail = new[] { "-o", staging, "--json" };
        var a = new List<string> { "convert" };
        switch (job.Action.Kind)
        {
            case ActionKind.Merge: a.AddRange(job.Inputs); a.AddRange(new[] { "--preset", "merge-pdf" }); break;
            case ActionKind.Compress:
                a.Add(job.Input);
                a.AddRange(FileClasses.Ext(job.Input) == "pdf" ? new[] { "--preset", "compress-pdf" }  // one mode: no --quality
                    : new[] { "--preset", "compress-image", "--quality", job.Level.Quality().ToString(CultureInfo.InvariantCulture) });
                break;
            case ActionKind.Convert: a.AddRange(new[] { job.Input, "--to", job.Action.Target! }); break;
            default: return new();
        }
        a.AddRange(tail);
        return a;
    }

    /// <summary>ffmpeg arguments for PNG / video / audio compress and for 720p. <c>-progress pipe:2</c> puts machine-readable progress on stderr.</summary>
    public static List<string> FfmpegArguments(Job job, string output)
    {
        var l = job.Level;
        var crf = l.VideoCrf().ToString(CultureInfo.InvariantCulture);
        var a = new List<string> { "-hide_banner", "-nostdin", "-nostats", "-y", "-progress", "pipe:2", "-i", job.Input };
        if (job.Action.Kind == ActionKind.Convert)  // 720p: never upscale; audio untouched
            a.AddRange(new[] { "-map", "0:v:0", "-map", "0:a?", "-vf", "scale=-2:'min(720,ih)'", "-c:v", "libx264", "-crf", crf, "-preset", "fast", "-pix_fmt", "yuv420p", "-c:a", "copy", "-movflags", "+faststart" });
        else switch (FileClasses.Of(job.Input))
        {
            case FileClass.Video:  // H.264 in MP4, audio copied as is
                a.AddRange(new[] { "-map", "0:v:0", "-map", "0:a?", "-c:v", "libx264", "-crf", crf, "-preset", "fast", "-pix_fmt", "yuv420p", "-c:a", "copy", "-movflags", "+faststart" });
                break;
            case FileClass.Audio:
                a.AddRange(new[] { "-vn", "-c:a", FileClasses.Ext(output) == "mp3" ? "libmp3lame" : "aac", "-b:a", l.AudioBitrate() });
                break;
            default:  // PNG: Ringan re-encodes without losing a pixel; the others reduce the palette (transparency is kept)
                if (l.PngColors() is { } n) a.AddRange(new[] { "-filter_complex", $"split[a][b];[a]palettegen=max_colors={n}[p];[b][p]paletteuse=dither=bayer:bayer_scale=3", "-frames:v", "1" });
                else a.AddRange(new[] { "-compression_level", "9", "-pred", "mixed", "-frames:v", "1" });
                break;
        }
        a.Add(output);
        return a;
    }

    /// <summary>Kompres must never hand back something bigger than what you gave it.</summary>
    public static string? NoGain(Job job, IEnumerable<string> outputs)
    {
        if (job.Action.Kind != ActionKind.Compress) return null;
        static long Size(string p) => File.Exists(p) ? new FileInfo(p).Length : 0;
        long before = Size(job.Input), after = outputs.Sum(Size);
        if (before <= 0 || after < before) return null;
        return $"Sudah sekecil ini: hasil tingkat {job.Level.Title()} ({Bytes.Format(after)}) tidak lebih kecil dari aslinya ({Bytes.Format(before)}).";
    }
}

public static class Bytes
{
    public static string Format(long b) => b switch
    {
        >= 1_000_000_000 => string.Create(CultureInfo.InvariantCulture, $"{b / 1e9:0.0} GB"),
        >= 1_000_000 => string.Create(CultureInfo.InvariantCulture, $"{b / 1e6:0.#} MB"),
        >= 1_000 => string.Create(CultureInfo.InvariantCulture, $"{b / 1e3:0} KB"),
        _ => $"{b} B",
    };
}

/// <summary>ffmpeg's stderr as progress: the input's <c>Duration: 00:00:03.00,</c> line once, then <c>out_time_us=…</c> blocks from <c>-progress</c>.
/// No duration (an image) means no events, so the Job stays indeterminate. Used by one reader thread only.</summary>
public sealed class FFmpegProgress
{
    double _total;

    public JobEvent? Event(string line)
    {
        if (_total == 0 && line.IndexOf("Duration: ", StringComparison.Ordinal) is var i and >= 0)
        {
            var p = new string(line[(i + 10)..].TakeWhile(c => c != ',').ToArray()).Split(':');
            if (p.Length == 3 && double.TryParse(p[0], NumberStyles.Float, CultureInfo.InvariantCulture, out var h)
                && double.TryParse(p[1], NumberStyles.Float, CultureInfo.InvariantCulture, out var m)
                && double.TryParse(p[2], NumberStyles.Float, CultureInfo.InvariantCulture, out var s)) _total = h * 3600 + m * 60 + s;
            return null;
        }
        if (_total > 0 && line.StartsWith("out_time_us=", StringComparison.Ordinal)
            && double.TryParse(line.AsSpan(12), NumberStyles.Float, CultureInfo.InvariantCulture, out var us))
            return new JobEvent(EventKind.Progress, Stage: "compress", Pct: Math.Clamp(us / 1e6 / _total * 100, 0, 99));  // 100 is the Job finishing
        return null;
    }
}
