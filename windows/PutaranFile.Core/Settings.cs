using System.Text.Json;
using System.Text.Json.Serialization;

namespace PutaranFile.Core;

/// <summary>The few knobs that change how a Job runs, saved as <c>settings.json</c> in the runtime home. Dragging stays one step: these only pick the defaults behind it.</summary>
public sealed class AppSettings
{
    public EdgeMode Edge { get; set; } = EdgeMode.Standar;
    public VideoPreset Video { get; set; } = VideoPreset.WebmAlpha;
    public string? OutputFolder { get; set; }  // null = next to the source file
    public CompressLevel Compress { get; set; } = CompressLevel.Seimbang;
    public FormatUsage Usage { get; set; } = new();
    /// <summary>First-Run Quick Setup was saved (or skipped) once.</summary>
    public bool HasCompletedOnboarding { get; set; }
    public StorageProfile Profile { get; set; } = StorageProfile.Photo;
    public DeviceMode Device { get; set; } = DeviceMode.Auto;

    static readonly JsonSerializerOptions Opts = new()
    {
        WriteIndented = true, PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
    };

    /// <summary>A missing or unreadable file gives the defaults (never an exception: a broken settings file must not stop the app).
    /// <paramref name="installed"/> = what is already on disk, so a PC set up before the user chose a profile starts on its real one.</summary>
    public static AppSettings Load(string path, StorageProfile? installed = null)
    {
        try
        {
            var text = File.ReadAllText(path);
            var s = JsonSerializer.Deserialize<AppSettings>(text, Opts) ?? new();
            using var doc = JsonDocument.Parse(text);
            if (!doc.RootElement.TryGetProperty("profile", out _) && installed is { } p) s.Profile = p;
            if (!Enum.IsDefined(s.Video)) s.Video = VideoPreset.WebmAlpha;
            return s;
        }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException)
        {
            return new AppSettings { Profile = installed ?? StorageProfile.Photo };
        }
    }

    public void Save(string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(this, Opts));
        File.Move(tmp, path, overwrite: true);
    }
}
