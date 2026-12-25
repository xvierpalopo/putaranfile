using System.Text.Json;

namespace PutaranFile.Core;

public enum Media { Photo, Video }

/// <summary>Video output preset. <see cref="Wire"/> is the value of <c>smart-rembg video --format</c>.</summary>
public enum VideoPreset { WebmAlpha, ProRes4444, Mp4Green, HevcAlpha }

public static class PresetInfo
{
    /// <summary>What the Windows UI offers: HEVC Alpha needs Apple's VideoToolbox, so WebM VP9 Alpha takes its place.</summary>
    public static readonly VideoPreset[] Offered = { VideoPreset.WebmAlpha, VideoPreset.ProRes4444, VideoPreset.Mp4Green };

    public static string Wire(this VideoPreset p) => p switch
    {
        VideoPreset.WebmAlpha => "webm-alpha", VideoPreset.ProRes4444 => "prores4444", VideoPreset.Mp4Green => "mp4-greenscreen", _ => "hevc-alpha",
    };
    public static string Title(this VideoPreset p) => p switch
    {
        VideoPreset.WebmAlpha => "WebM VP9 Alpha (Transparan Ringan)", VideoPreset.ProRes4444 => "ProRes 4444 (Transparan Editing)",
        VideoPreset.Mp4Green => "MP4 H.264 (Green Screen)", _ => "HEVC Alpha (Transparan Ringan)",
    };
    public static string ShortTitle(this VideoPreset p) => p switch
    {
        VideoPreset.WebmAlpha => "WebM Alpha", VideoPreset.ProRes4444 => "ProRes 4444", VideoPreset.Mp4Green => "MP4 Green", _ => "HEVC Alpha",
    };
    public static string Hint(this VideoPreset p) => p switch
    {
        VideoPreset.WebmAlpha => "Transparan dan ringan. Untuk browser, OBS, dan editor yang membaca WebM.",
        VideoPreset.ProRes4444 => "Transparan, kualitas penuh. Untuk Premiere dan After Effects.",
        VideoPreset.Mp4Green => "Latar hijau #00FF00, ringan, jalan di semua editor dan player.",
        _ => "Transparan dan ringan. Hanya untuk Apple.",
    };
    public static string Suffix(this VideoPreset p) => p switch
    {
        VideoPreset.WebmAlpha => "webm_alpha", VideoPreset.ProRes4444 => "prores4444", VideoPreset.Mp4Green => "greenscreen", _ => "hevc_alpha",
    };
    public static string Extension(this VideoPreset p) => p switch { VideoPreset.Mp4Green => "mp4", VideoPreset.WebmAlpha => "webm", _ => "mov" };
}

/// <summary>How tight the cut-out hugs the subject; <see cref="Wire"/> = <c>smart-rembg --edge-mode</c>.</summary>
public enum EdgeMode { Halus, Standar, Ketat }

public enum DeviceMode { Auto, Cpu }

/// <summary>What gets installed. Wire value = <c>smart-rembg setup --profile</c>.</summary>
public enum StorageProfile { Core, Photo, Full }

public enum CompressLevel { Ringan, Seimbang, Kuat }

public static class LevelInfo
{
    public static string Wire(this Enum e) => e.ToString().ToLowerInvariant();
    public static string Title(this Enum e) => e.ToString();
    /// <summary>JPG / WebP / HEIC quality, <c>filee --quality</c>.</summary>
    public static int Quality(this CompressLevel l) => l switch { CompressLevel.Ringan => 85, CompressLevel.Seimbang => 70, _ => 50 };
    /// <summary>H.264 constant rate factor (higher = smaller).</summary>
    public static int VideoCrf(this CompressLevel l) => l switch { CompressLevel.Ringan => 20, CompressLevel.Seimbang => 26, _ => 32 };
    public static string AudioBitrate(this CompressLevel l) => l switch { CompressLevel.Ringan => "256k", CompressLevel.Seimbang => "160k", _ => "96k" };
    /// <summary>PNG palette size; null = lossless re-encode.</summary>
    public static int? PngColors(this CompressLevel l) => l switch { CompressLevel.Ringan => null, CompressLevel.Seimbang => 256, _ => 64 };
}

public static class ProfileInfo
{
    public static string Title(this StorageProfile p) => p switch { StorageProfile.Core => "Konversi saja", StorageProfile.Photo => "+ Remove BG Foto", _ => "+ Foto & Video" };
    public static string Detail(this StorageProfile p) => p switch
    {
        StorageProfile.Core => "Konversi dan Kompres. Tanpa AI, tanpa Python.",
        StorageProfile.Photo => "Hapus latar foto dengan BiRefNet. Tanpa PyTorch.",
        _ => "Foto dan video (MatAnyone, PyTorch). Paling besar.",
    };
    public static bool NeedsPython(this StorageProfile p) => p != StorageProfile.Core;
    /// <summary>Smaller to bigger: a pack includes everything a lower rank has.</summary>
    public static int Rank(this StorageProfile p) => p switch { StorageProfile.Core => 0, StorageProfile.Photo => 1, _ => 2 };
}

public enum Side { A, B }

public enum JobState { Queued, Running, Done, Failed, Cancelled }

public enum EventKind { Start, Progress, Done, Error, Cancelled, Doctor }

/// <summary>One NDJSON line of <c>smart-rembg</c> (or a <c>filee</c> progress line). <see cref="Decode"/> never throws.</summary>
public sealed record JobEvent(EventKind Kind, string Stage = "", double Pct = 0, string[]? Outputs = null, double ElapsedS = 0,
                              string Code = "", string Message = "", bool Ok = false, string[]? Missing = null)
{
    public static JobEvent? Decode(string line)
    {
        try
        {
            using var doc = JsonDocument.Parse(line);
            var r = doc.RootElement;
            if (r.ValueKind != JsonValueKind.Object || !r.TryGetProperty("event", out var ev)) return null;
            string S(string n) => r.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? "" : "";
            double? D(string n) => r.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : null;
            string[] A(string n) => r.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.Array
                ? v.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString()!).ToArray() : Array.Empty<string>();
            switch (ev.GetString())
            {
                case "start": return new JobEvent(EventKind.Start);
                // `fraction` (0..1) is what `filee --json` prints on stderr; `pct` (0..100) is smart-rembg's
                case "progress":
                    var pct = D("pct") ?? D("fraction") * 100;
                    return pct is null ? null : new JobEvent(EventKind.Progress, Stage: S("stage") is { Length: > 0 } s ? s : "convert", Pct: Math.Clamp(pct.Value, 0, 100));
                case "done": return new JobEvent(EventKind.Done, Outputs: A("outputs"), ElapsedS: D("elapsed_s") ?? 0);
                case "error": return new JobEvent(EventKind.Error, Code: S("code") is { Length: > 0 } c ? c : "E_RUNTIME", Message: S("message"));
                case "cancelled": return new JobEvent(EventKind.Cancelled);
                case "doctor": return new JobEvent(EventKind.Doctor, Ok: r.TryGetProperty("ok", out var ok) && ok.ValueKind == JsonValueKind.True, Missing: A("missing"));
                default: return null;
            }
        }
        catch (JsonException) { return null; }
    }
}
