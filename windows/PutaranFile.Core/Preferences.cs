using System.Text.Json;
using System.Text.Json.Serialization;

namespace PutaranFile.Core;

// v0.4.0: what the Control Center edits. Same rules, same names as Sources/DonutCore/Preferences.swift (the macOS app); the macOS tests and these
// tests pin the same behaviour. Persisted spelling = the enum name in camelCase. The FIRST member of every enum is its default:
// LenientEnums turns any unknown value into it, so a hand-edited or newer settings file never resets the others.

/// <summary>Modifier keys held at the moment a drag starts.</summary>
[Flags] public enum HeldKeys { None = 0, Shift = 1, Control = 2, Alt = 4 }

/// <summary>What is held while dragging a file out of Explorer to open the Donut. v0.3.0 used Ctrl; since v0.4.0 the default is Shift (Ctrl+drag means copy and Ctrl+click toggles the selection in Explorer).</summary>
public enum DragModifier { Shift, Ctrl, Alt, CtrlAlt, None }

/// <summary>The mouse button that drags the file. Left is the normal drag; middle needs no OLE drag, so it uses what Explorer has selected; right is the shell's "drag with the right button".</summary>
public enum DragButton { Left, Middle, Right }

/// <summary>The key that turns the Donut between Side A and B. <c>None</c> = scroll wheel only: Tab is never captured, so Alt+Tab keeps switching windows.</summary>
public enum FlipKey { Tab, Space, E, None }

public enum GestureKey { Flip, Cancel }

public enum DonutSize { Normal, Kecil, Besar }
public enum GlassClarity { Bening, Seimbang }
public enum AccentChoice { Ungu, Navy, Mono, Biru, Hijau }  // Ungu = the colour of the logo, the default since v0.4.0
public enum AppearanceMode { Sistem, Terang, Gelap }

/// <summary>The six groups the Donut editor shows. Every <see cref="FileClass"/> belongs to exactly one (spreadsheets and presentations are "Dokumen").</summary>
public enum DonutCategory { Foto, Video, Pdf, Dokumen, Audio, Arsip }

public static class Prefs
{
    public const int VkEscape = 0x1B;

    public static HeldKeys Keys(this DragModifier m) => m switch
    {
        DragModifier.Ctrl => HeldKeys.Control, DragModifier.Alt => HeldKeys.Alt, DragModifier.Shift => HeldKeys.Shift, DragModifier.None => HeldKeys.None, _ => HeldKeys.Control | HeldKeys.Alt,
    };
    public static string Title(this DragModifier m) => m switch { DragModifier.Ctrl => "Ctrl", DragModifier.Alt => "Alt", DragModifier.Shift => "Shift", DragModifier.None => "Tanpa modifier", _ => "Ctrl + Alt" };
    public static string Title(this DragButton b) => b switch { DragButton.Middle => "Klik Tengah", DragButton.Right => "Klik Kanan", _ => "Klik Kiri" };
    public static string Hint(this DragButton b) => b switch
    {
        DragButton.Middle => "Tekan roda mouse di atas file lalu geser. Explorer tidak menyeret file dengan klik tengah, jadi Donut memakai file yang sedang terpilih; lepas di atas irisan untuk memilih.",
        DragButton.Right => "Seret dengan klik kanan, seperti menu \"salin / pindah ke sini\" milik Windows. Lepas di atas irisan.",
        _ => "Seret biasa dengan klik kiri.",
    };

    /// <summary>Windows virtual-key code (Tab 0x09, Space 0x20, E 0x45); null for <see cref="FlipKey.None"/>.</summary>
    public static int? VirtualKey(this FlipKey k) => k switch { FlipKey.Tab => 0x09, FlipKey.Space => 0x20, FlipKey.E => 0x45, _ => null };
    public static string Title(this FlipKey k) => k switch { FlipKey.Tab => "Tab", FlipKey.Space => "Spasi", FlipKey.E => "E", _ => "Tidak ada (Scroll saja)" };

    public static string Title(this DonutSize s) => s.ToString();
    public static double Scale(this DonutSize s) => s switch { DonutSize.Kecil => 0.85, DonutSize.Besar => 1.25, _ => 1 };
    public static string Title(this GlassClarity c) => c == GlassClarity.Bening ? "Bening" : "Seimbang (Kontras Tinggi)";
    public static string Hint(this GlassClarity c) => c == GlassClarity.Bening ? "Kaca setipis mungkin: latar tetap kelihatan." : "Kaca sedikit lebih pekat: label tetap terbaca di wallpaper ramai atau mode terang.";
    public static string Title(this AccentChoice a) => a switch { AccentChoice.Ungu => "Ungu (Bawaan)", AccentChoice.Navy => "Navy", AccentChoice.Mono => "Monokrom", _ => a.ToString() };
    public static string Title(this AppearanceMode m) => m.ToString();

    /// <summary>0xRRGGBB. Navy and monochrome flip to a light tint on a dark window, where the dark one would vanish.</summary>
    public static uint Rgb(this AccentChoice a, bool dark) => a switch
    {
        AccentChoice.Navy => dark ? 0x8AA4FFu : 0x1E3A8Au, AccentChoice.Mono => dark ? 0xE6E6EAu : 0x2B2B30u, AccentChoice.Biru => dark ? 0x4DA3FFu : 0x0A66E0u,
        AccentChoice.Ungu => dark ? 0xAE84F4u : 0x7D39EEu, _ => dark ? 0x34D27Au : 0x1F9D55u,
    };

    /// <summary>Is a drag with <paramref name="pressed"/> held a request for the Donut? Holding more than required still counts (v0.3.0: Ctrl+Shift worked).</summary>
    public static bool Triggers(this AppSettings s, HeldKeys pressed) => s.DragTriggerEnabled && ModifierWorks(s) && pressed.HasFlag(s.DragModifier.Keys());

    /// <summary>"Tanpa modifier" on the left button would open the Donut for every file drag in Explorer, so it only works with the middle or right button; with the left button it is the Hold-to-Open mode alone.</summary>
    public static bool ModifierWorks(this AppSettings s) => s.DragModifier != DragModifier.None || s.DragButton != DragButton.Left;

    /// <summary>Hold-to-Open: after the drag has started, keeping the pointer still for <see cref="AppSettings.HoldToOpenMs"/> opens the Donut, no key needed.</summary>
    public static bool HoldOpens(this AppSettings s) => s.DragTriggerEnabled && s.HoldToOpenEnabled;
    /// <summary>The pointer may wobble this many pixels and still count as being still.</summary>
    public const int HoldTolerance = 6;
    public static bool HoldElapsed(this AppSettings s, double stillMs) => stillMs >= s.HoldToOpenMs;

    /// <summary>Has the pointer moved far enough from where the button went down for it to be a drag (and not a click)?</summary>
    public static bool DragDistanceReached(this AppSettings s, int dx, int dy) => (long)dx * dx + (long)dy * dy >= (long)s.DragDistance * s.DragDistance;

    /// <summary>The ways the user has to open the Donut right now, as short phrases ("seret + Shift", "seret lalu tahan 450 ms", "Ctrl+Shift+Space"). The drag comes first on purpose: with Shift (or Ctrl) already held, pressing on a file changes what Explorer has selected (a whole range with Shift). Empty = none (the whole trigger is off).</summary>
    public static List<string> OpenWays(this AppSettings s)
    {
        var w = new List<string>();
        if (s.DragTriggerEnabled)
        {
            if (ModifierWorks(s)) w.Add((s.DragButton == DragButton.Left ? "seret" : "seret " + s.DragButton.Title().ToLowerInvariant()) + (s.DragModifier == DragModifier.None ? "" : " + " + s.DragModifier.Title()));
            if (s.HoldToOpenEnabled) w.Add($"seret lalu tahan {s.HoldToOpenMs} ms");
        }
        if (s.GlobalShortcutEnabled) w.Add(s.GlobalShortcutKeys.ToString());
        return w;
    }

    /// <summary>What a key press does while the Donut is up. Esc always cancels; any other key, Tab included, is left alone unless it is the chosen flip key.</summary>
    public static GestureKey? KeyAction(this AppSettings s, int vk) => vk == VkEscape ? GestureKey.Cancel : s.FlipKey.VirtualKey() == vk ? GestureKey.Flip : null;

    /// <summary>With no flip key the wheel is the only way to Side B, so it cannot be switched off.</summary>
    public static bool WheelFlips(this AppSettings s) => s.ScrollToFlipEnabled || s.FlipKey == FlipKey.None;

    /// <summary>"Tab atau scroll": what the Donut caption tells the user.</summary>
    public static string FlipWays(this AppSettings s)
    {
        var key = s.FlipKey == FlipKey.None ? null : s.FlipKey.Title();
        return key is null ? "Scroll" : s.WheelFlips() ? $"{key} atau scroll" : key;
    }

    public static string Title(this DonutCategory c) => c == DonutCategory.Pdf ? "PDF" : c.ToString();
    public static string Symbol(this DonutCategory c) => c switch
    {
        DonutCategory.Foto => "photo", DonutCategory.Video => "film", DonutCategory.Pdf => "pdf", DonutCategory.Dokumen => "doc", DonutCategory.Audio => "audio", _ => "archive",
    };
    public static IReadOnlyList<FileClass> Classes(this DonutCategory c) => c switch
    {
        DonutCategory.Foto => new[] { FileClass.Photo }, DonutCategory.Video => new[] { FileClass.Video }, DonutCategory.Pdf => new[] { FileClass.Pdf },
        DonutCategory.Audio => new[] { FileClass.Audio }, DonutCategory.Arsip => new[] { FileClass.Archive },
        _ => new[] { FileClass.Document, FileClass.Text, FileClass.Spreadsheet, FileClass.Presentation },
    };
    public static DonutCategory CategoryOf(this FileClass c) => Enum.GetValues<DonutCategory>().First(k => k.Classes().Contains(c));

    /// <summary>Nothing here exists on disk: only the extension matters to the planner. Two PDFs, because Merge appears only for several.</summary>
    public static IReadOnlyList<string> SampleFiles(this DonutCategory c)
    {
        var ext = c switch { DonutCategory.Foto => "jpg", DonutCategory.Video => "mp4", DonutCategory.Pdf => "pdf", DonutCategory.Dokumen => "docx", DonutCategory.Audio => "mp3", _ => "zip" };
        var one = Path.Combine(Path.GetTempPath(), "putaranfile-preview", $"contoh.{ext}");
        return c == DonutCategory.Pdf ? new[] { one, Path.Combine(Path.GetTempPath(), "putaranfile-preview", "contoh-2.pdf") } : new[] { one };
    }

    /// <summary>Every Slice the category can show on <paramref name="side"/>, as the default would lay it out and including the target the sample's own format would hide.
    /// This is what the Donut editor lists; the user's order and switches are applied on top by <see cref="DonutLayout"/>.</summary>
    public static List<Slice> EditorSlices(this DonutCategory c, Side side, AppSettings s)
    {
        var plain = s.CloneForPlanning();
        return SlicePlanner.RawSlices(side, c.SampleFiles(), plain, allTargets: true, access: RemoveBgAccess.All);
    }
}

/// <summary>How the app was started, and what that means for its windows. <c>--background</c> is what Launch at Login passes (the Run value in the registry).</summary>
public static class LaunchMode
{
    public const string BackgroundFlag = "--background";

    public static bool IsBackground(IEnumerable<string> args) => args.Contains(BackgroundFlag);
    /// <summary>Manual launches show the Control Center (unless the user turned that off); a background launch never does.</summary>
    public static bool OpensControlCenter(bool background, AppSettings s) => !background && s.OpenWindowOnManualLaunch;
    /// <summary>Closing the window: keep running as a tray app (true) or quit (false).</summary>
    public static bool CloseKeepsRunning(AppSettings s) => s.CloseWindowToTray;
}

/// <summary>Launch at Login: one value under <c>HKCU\Software\Microsoft\Windows\CurrentVersion\Run</c> (no admin rights) that starts the exe with <c>--background</c>.</summary>
public static class LoginItem
{
    public const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run", ValueName = "PutaranFile";

    public static string Command(string exe) => $"\"{exe}\" {LaunchMode.BackgroundFlag}";

    public static void Enable(IRegistry reg, string exe) { ExplorerMenu.CheckExe(exe); reg.SetValue(KeyPath, ValueName, Command(exe)); }
    public static void Disable(IRegistry reg) => reg.DeleteValue(KeyPath, ValueName);
    public static bool IsEnabled(IRegistry reg) => reg.GetValue(KeyPath, ValueName) is not null;

    /// <summary>The app was moved or updated in place: point the Run value at the exe that is running now. Returns whether anything changed.</summary>
    public static bool Refresh(IRegistry reg, string exe)
    {
        if (!IsEnabled(reg) || reg.GetValue(KeyPath, ValueName) == Command(exe)) return false;
        Enable(reg, exe);
        return true;
    }
}

/// <summary>The user's order and switches per category. Slices are identified by <see cref="Slice.Id"/>; order and "hidden" are per category rather than per face,
/// so Adaptive Ranking moving a format from Side B to A does not undo a choice.</summary>
public sealed class DonutLayout
{
    public sealed class Entry
    {
        public List<string> Order { get; set; } = new();
        public List<string> Hidden { get; set; } = new();
    }

    public Dictionary<string, Entry> Entries { get; set; } = new();

    public bool IsDefault() => Entries.Count == 0;
    public bool IsCustomized(DonutCategory c) => Entries.ContainsKey(c.ToString());
    public bool IsHidden(string id, DonutCategory c) => Entries.TryGetValue(c.ToString(), out var e) && e.Hidden.Contains(id);

    /// <summary>Listed ids first in that order, everything else after them in its default order, hidden ones removed.
    /// If that would leave nothing, the face stays complete: a Donut with no Slice would never appear.</summary>
    public List<Slice> Apply(IReadOnlyList<Slice> slices, DonutCategory c)
    {
        if (!Entries.TryGetValue(c.ToString(), out var e)) return slices.ToList();
        var kept = Ordered(slices, c).Where(s => !e.Hidden.Contains(s.Id)).ToList();
        return kept.Count == 0 ? slices.ToList() : kept;
    }

    /// <summary>Only the order: hidden Slices stay in the list (the editor shows them switched off).</summary>
    public List<Slice> Ordered(IReadOnlyList<Slice> slices, DonutCategory c)
    {
        if (!Entries.TryGetValue(c.ToString(), out var e) || e.Order.Count == 0) return slices.ToList();
        int Rank(Slice s) { var i = e.Order.IndexOf(s.Id); return i < 0 ? int.MaxValue : i; }
        return slices.Select((s, i) => (s, i)).OrderBy(x => Rank(x.s)).ThenBy(x => x.i).Select(x => x.s).ToList();  // OrderBy is stable; ThenBy keeps it explicit
    }

    public void SetOrder(IEnumerable<string> ids, DonutCategory c) => Edit(c, e => e.Order = ids.ToList());

    public void SetHidden(string id, bool hidden, DonutCategory c) => Edit(c, e => { e.Hidden.RemoveAll(x => x == id); if (hidden) e.Hidden.Add(id); });

    public void Reset(DonutCategory c) => Entries.Remove(c.ToString());
    public void ResetAll() => Entries.Clear();

    void Edit(DonutCategory c, Action<Entry> change)
    {
        var key = c.ToString();
        var e = Entries.TryGetValue(key, out var have) ? have : new Entry();
        change(e);
        if (e.Order.Count == 0 && e.Hidden.Count == 0) Entries.Remove(key); else Entries[key] = e;
    }

    public DonutLayout Clone() => new() { Entries = Entries.ToDictionary(kv => kv.Key, kv => new Entry { Order = kv.Value.Order.ToList(), Hidden = kv.Value.Hidden.ToList() }) };
}

/// <summary>The v0.4.0 enums never throw on a value they do not know: the first member (the default) is used instead. Must come before the general enum converter.</summary>
public sealed class LenientEnums : JsonConverterFactory
{
    static readonly HashSet<Type> Known = new() { typeof(DragModifier), typeof(FlipKey), typeof(DonutSize), typeof(GlassClarity), typeof(AccentChoice), typeof(AppearanceMode), typeof(DragButton), typeof(Side) };
    public override bool CanConvert(Type t) => Known.Contains(t);
    public override JsonConverter CreateConverter(Type t, JsonSerializerOptions o) => (JsonConverter)Activator.CreateInstance(typeof(Conv<>).MakeGenericType(t))!;

    sealed class Conv<T> : JsonConverter<T> where T : struct, Enum
    {
        public override T Read(ref Utf8JsonReader r, Type t, JsonSerializerOptions o)
        {
            if (r.TokenType == JsonTokenType.String && Enum.TryParse<T>(r.GetString(), true, out var v) && Enum.IsDefined(v)) return v;
            if (r.TokenType == JsonTokenType.Number && r.TryGetInt32(out var n) && Enum.IsDefined(typeof(T), n)) return (T)Enum.ToObject(typeof(T), n);
            r.Skip();
            return default;
        }
        public override void Write(Utf8JsonWriter w, T v, JsonSerializerOptions o) => w.WriteStringValue(JsonNamingPolicy.CamelCase.ConvertName(v.ToString()));
    }
}
