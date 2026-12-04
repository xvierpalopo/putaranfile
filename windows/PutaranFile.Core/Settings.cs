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

    // v0.4.0 startup and window. Every key added after v0.3.0 has the old behaviour as its default, so an upgraded settings.json keeps its values.
    public bool LaunchAtLogin { get; set; }
    /// <summary>A background launch never opens the Control Center, whatever this says.</summary>
    public bool OpenWindowOnManualLaunch { get; set; } = true;
    /// <summary>Closing the window keeps the tray app (and drag-to-Donut) running.</summary>
    public bool CloseWindowToTray { get; set; } = true;

    // gestures
    public bool DragTriggerEnabled { get; set; } = true;
    public DragModifier DragModifier { get; set; } = DragModifier.Shift;
    public FlipKey FlipKey { get; set; } = FlipKey.Tab;
    public bool ScrollToFlipEnabled { get; set; } = true;
    /// <summary>The face the Donut opens on.</summary>
    public Side StartSide { get; set; } = Side.A;
    public DragButton DragButton { get; set; } = DragButton.Left;
    /// <summary>Hold-to-Open: pause the pointer during a drag and the Donut opens without any key. Off by default: a pause is natural while dragging.</summary>
    public bool HoldToOpenEnabled { get; set; }
    int _holdMs = 450, _distance = 12;
    public int HoldToOpenMs { get => _holdMs; set => _holdMs = Math.Clamp(value, 250, 1000); }
    /// <summary>Pixels the pointer must travel from the button press before it counts as a drag.</summary>
    public int DragDistance { get => _distance; set => _distance = Math.Clamp(value, 8, 40); }
    /// <summary>A global shortcut that opens the Donut at the cursor for what is selected in Explorer, no drag needed.</summary>
    public bool GlobalShortcutEnabled { get; set; }
    string _shortcut = Shortcut.Default.ToString();
    public string GlobalShortcut { get => _shortcut; set => _shortcut = Shortcut.TryParse(value, out var sc) ? sc.ToString() : Shortcut.Default.ToString(); }
    [JsonIgnore] public Shortcut GlobalShortcutKeys => Shortcut.TryParse(_shortcut, out var sc) ? sc : Shortcut.Default;

    // look
    public DonutSize DonutSize { get; set; } = DonutSize.Normal;
    public GlassClarity GlassClarity { get; set; } = GlassClarity.Bening;
    public AccentChoice Accent { get; set; } = AccentChoice.Ungu;
    public AppearanceMode Appearance { get; set; } = AppearanceMode.Sistem;
    /// <summary>Per-category order and switches of the Donut's Slices.</summary>
    public DonutLayout Layout { get; set; } = new();

    static readonly JsonSerializerOptions Opts = new()
    {
        WriteIndented = true, PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new LenientEnums(), new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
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

    /// <summary>A copy without the user's usage ranking and layout: the Donut editor lists the default faces.</summary>
    public AppSettings CloneForPlanning() { var c = (AppSettings)MemberwiseClone(); c.Usage = new(); c.Layout = new(); return c; }

    public void Save(string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(this, Opts));
        File.Move(tmp, path, overwrite: true);
    }
}
