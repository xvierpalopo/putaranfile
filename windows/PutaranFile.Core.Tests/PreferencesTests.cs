using System.Text.Json;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>v0.4.0: Control Center settings, gestures, silent launch, per-category Donut layout. Mirrors Tests/DonutCoreTests/PreferencesTests.swift.</summary>
public class PreferencesTests
{
    sealed class MemoryRegistry : IRegistry
    {
        public readonly Dictionary<string, string> Values = new();
        public void SetValue(string keyPath, string? name, string value) => Values[keyPath + "|" + name] = value;
        public string? GetValue(string keyPath, string? name) => Values.GetValueOrDefault(keyPath + "|" + name);
        public void DeleteTree(string keyPath) { foreach (var k in Values.Keys.Where(k => k.StartsWith(keyPath)).ToList()) Values.Remove(k); }
        public void DeleteValue(string keyPath, string name) => Values.Remove(keyPath + "|" + name);
    }

    static readonly string Preview = Path.Combine(Path.GetTempPath(), "putaranfile-preview");
    static string[] Photo => new[] { Path.Combine(Preview, "a.jpg") };
    static List<string> Ids(Side side, AppSettings s, params string[]? files) => SlicePlanner.Slices(side, files is { Length: > 0 } ? files : Photo, s).Select(x => x.Id).ToList();

    // ---- migration

    /// <summary>Exactly what a v0.3.0 install wrote (AppSettings.Save before M8): none of the new keys.</summary>
    const string V030 = """
        { "edge": "ketat", "video": "prores4444", "outputFolder": "D:\\Hasil", "compress": "kuat",
          "usage": { "counts": { "Photo": { "jpg": 7 } } }, "hasCompletedOnboarding": true, "profile": "full", "device": "cpu" }
        """;

    [Fact]
    public void V030SettingsSurviveTheUpgradeAndGetTheNewDefaults()
    {
        using var t = new TempDir();
        File.WriteAllText(t.Sub("settings.json"), V030);
        var s = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((EdgeMode.Ketat, VideoPreset.ProRes4444, CompressLevel.Kuat, StorageProfile.Full, DeviceMode.Cpu), (s.Edge, s.Video, s.Compress, s.Profile, s.Device));
        Assert.Equal(@"D:\Hasil", s.OutputFolder);
        Assert.True(s.HasCompletedOnboarding);
        Assert.Equal(7, s.Usage.Count(FileClass.Photo, "jpg"));

        // new knobs: the old behaviour stays the default
        Assert.False(s.LaunchAtLogin); Assert.True(s.OpenWindowOnManualLaunch); Assert.True(s.CloseWindowToTray);
        Assert.True(s.DragTriggerEnabled); Assert.Equal(DragModifier.Shift, s.DragModifier); Assert.Equal(FlipKey.Tab, s.FlipKey); Assert.True(s.ScrollToFlipEnabled);
        Assert.Equal((DonutSize.Normal, GlassClarity.Bening, AccentChoice.Ungu, AppearanceMode.Sistem), (s.DonutSize, s.GlassClarity, s.Accent, s.Appearance));
        Assert.True(s.Layout.IsDefault());

        // saving the migrated settings must not lose either generation
        s.Save(t.Sub("settings.json"));
        var back = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((EdgeMode.Ketat, StorageProfile.Full, 7), (back.Edge, back.Profile, back.Usage.Count(FileClass.Photo, "jpg")));
    }

    [Fact]
    public void EveryNewSettingRoundTrips()
    {
        using var t = new TempDir();
        var s = new AppSettings
        {
            LaunchAtLogin = true, OpenWindowOnManualLaunch = false, CloseWindowToTray = false, DragTriggerEnabled = false, DragModifier = DragModifier.CtrlAlt, FlipKey = FlipKey.None,
            ScrollToFlipEnabled = false, DonutSize = DonutSize.Besar, GlassClarity = GlassClarity.Seimbang, Accent = AccentChoice.Ungu, Appearance = AppearanceMode.Gelap,
        };
        s.Layout.SetHidden("convert-pdf", true, DonutCategory.Foto); s.Layout.SetOrder(new[] { "convert-webp", "compress" }, DonutCategory.Foto);
        s.Save(t.Sub("settings.json"));
        var b = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((true, false, false, false, DragModifier.CtrlAlt, FlipKey.None, false), (b.LaunchAtLogin, b.OpenWindowOnManualLaunch, b.CloseWindowToTray, b.DragTriggerEnabled, b.DragModifier, b.FlipKey, b.ScrollToFlipEnabled));
        Assert.Equal((DonutSize.Besar, GlassClarity.Seimbang, AccentChoice.Ungu, AppearanceMode.Gelap), (b.DonutSize, b.GlassClarity, b.Accent, b.Appearance));
        Assert.True(b.Layout.IsHidden("convert-pdf", DonutCategory.Foto));
        Assert.Equal(new[] { "convert-webp", "compress" }, b.Layout.Entries["Foto"].Order);
        var json = File.ReadAllText(t.Sub("settings.json"));
        Assert.Contains("\"dragModifier\": \"ctrlAlt\"", json); Assert.Contains("\"flipKey\": \"none\"", json);
        Assert.DoesNotContain("isDefault", json);  // computed members are not part of the file
    }

    [Fact]
    public void AnUnknownValueInOneNewFieldFallsBackToItsDefaultAndKeepsEverythingElse()
    {
        using var t = new TempDir();
        File.WriteAllText(t.Sub("settings.json"), """{ "compress": "kuat", "dragModifier": "hyper", "flipKey": 99, "donutSize": {"x":1}, "accent": "hijau" }""");
        var s = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((CompressLevel.Kuat, AccentChoice.Hijau), (s.Compress, s.Accent));  // not reset by the bad neighbours
        Assert.Equal((DragModifier.Shift, FlipKey.Tab, DonutSize.Normal), (s.DragModifier, s.FlipKey, s.DonutSize));
    }

    [Fact]
    public void TheFirstMemberOfEveryNewEnumIsItsDefault()  // LenientEnums relies on it
    {
        var d = new AppSettings();
        Assert.Equal(default, d.DragModifier); Assert.Equal(default, d.FlipKey); Assert.Equal(default, d.DonutSize);
        Assert.Equal(default, d.DragButton); Assert.Equal(default, d.StartSide); Assert.Equal(default, d.GlassClarity); Assert.Equal(default, d.Accent); Assert.Equal(default, d.Appearance);
    }

    // ---- gestures

    [Fact]
    public void DragModifierDefaultsToShiftAndCombinationsNeedBothKeys()
    {
        var s = new AppSettings();
        Assert.True(s.Triggers(HeldKeys.Shift)); Assert.False(s.Triggers(HeldKeys.None)); Assert.False(s.Triggers(HeldKeys.Alt));
        s.DragModifier = DragModifier.CtrlAlt;
        Assert.False(s.Triggers(HeldKeys.Control)); Assert.False(s.Triggers(HeldKeys.Alt)); Assert.True(s.Triggers(HeldKeys.Control | HeldKeys.Alt));
        s.DragModifier = DragModifier.Alt;
        Assert.True(s.Triggers(HeldKeys.Alt)); Assert.False(s.Triggers(HeldKeys.Control));
        s.DragModifier = DragModifier.Shift;
        Assert.True(s.Triggers(HeldKeys.Shift)); Assert.False(s.Triggers(HeldKeys.Alt));
        s.DragModifier = DragModifier.Ctrl; s.DragTriggerEnabled = false;
        Assert.False(s.Triggers(HeldKeys.Control));  // switched off: no modifier starts a Donut
    }

    [Fact]
    public void FlipKeyNoneNeverCapturesTabSoAltTabKeepsSwitchingWindows()
    {
        var s = new AppSettings();
        Assert.Equal(GestureKey.Flip, s.KeyAction(0x09)); Assert.Equal(GestureKey.Cancel, s.KeyAction(0x1B)); Assert.Null(s.KeyAction(0x20));
        s.FlipKey = FlipKey.Space;
        Assert.Equal(GestureKey.Flip, s.KeyAction(0x20)); Assert.Null(s.KeyAction(0x09));
        s.FlipKey = FlipKey.E;
        Assert.Equal(GestureKey.Flip, s.KeyAction(0x45)); Assert.Null(s.KeyAction(0x09));
        s.FlipKey = FlipKey.None;
        Assert.Null(s.KeyAction(0x09)); Assert.Null(s.KeyAction(0x20)); Assert.Null(s.KeyAction(0x45));  // nothing but Esc: the hook returns without swallowing Tab
        Assert.Equal(GestureKey.Cancel, s.KeyAction(0x1B));
        Assert.Null(FlipKey.None.VirtualKey());
    }

    [Fact]
    public void NoneKeyMeansTheWheelIsTheOnlyWayEvenIfItWasSwitchedOff()
    {
        var s = new AppSettings { FlipKey = FlipKey.None, ScrollToFlipEnabled = false };
        Assert.True(s.WheelFlips());  // otherwise Side B would be unreachable
        s.FlipKey = FlipKey.Tab; Assert.False(s.WheelFlips());
        s.ScrollToFlipEnabled = true; Assert.True(s.WheelFlips());
    }

    [Fact]
    public void TheCaptionHintNamesTheRealWaysToFlip()
    {
        var s = new AppSettings();
        Assert.Equal("Tab atau scroll", s.FlipWays());
        s.FlipKey = FlipKey.None; Assert.Equal("Scroll", s.FlipWays());
        s.FlipKey = FlipKey.Space; s.ScrollToFlipEnabled = false; Assert.Equal("Spasi", s.FlipWays());
        s.FlipKey = FlipKey.E; s.ScrollToFlipEnabled = true; Assert.Equal("E atau scroll", s.FlipWays());
    }

    // ---- silent launch

    [Fact]
    public void BackgroundLaunchNeverOpensTheControlCenterButAManualOneDoes()
    {
        var s = new AppSettings();
        var bg = LaunchMode.IsBackground(new[] { "--background" }); var manual = LaunchMode.IsBackground(Array.Empty<string>());
        Assert.True(bg); Assert.False(manual);
        Assert.False(LaunchMode.OpensControlCenter(bg, s)); Assert.True(LaunchMode.OpensControlCenter(manual, s));
        Assert.False(LaunchMode.OpensControlCenter(manual, new AppSettings { OpenWindowOnManualLaunch = false }));
        Assert.False(LaunchMode.OpensControlCenter(bg, new AppSettings { OpenWindowOnManualLaunch = true }));
        Assert.True(LaunchMode.CloseKeepsRunning(s)); Assert.False(LaunchMode.CloseKeepsRunning(new AppSettings { CloseWindowToTray = false }));
        Assert.Empty(ExplorerMenu.FilesFromArgs(new[] { "--background" }));  // the flag is never mistaken for a file
    }

    [Fact]
    public void LaunchAtLoginIsOneRunValueUnderHkcuWithTheBackgroundFlag()
    {
        var reg = new MemoryRegistry(); var exe = Path.Combine(Path.GetTempPath(), "Put & Co (x86)", "PutaranFile.exe");
        Assert.False(LoginItem.IsEnabled(reg));
        LoginItem.Enable(reg, exe);
        Assert.Equal(@"Software\Microsoft\Windows\CurrentVersion\Run|PutaranFile", Assert.Single(reg.Values.Keys));  // HKCU Run: no admin, nothing machine-wide
        Assert.Equal($"\"{exe}\" --background", reg.Values.Values.Single());
        Assert.True(LoginItem.IsEnabled(reg));
        LoginItem.Enable(reg, exe); Assert.Single(reg.Values);  // idempotent
        LoginItem.Disable(reg);
        Assert.Empty(reg.Values); Assert.False(LoginItem.IsEnabled(reg));
        LoginItem.Disable(reg);  // already gone: no error
        Assert.Throws<ArgumentException>(() => LoginItem.Enable(reg, "relative/PutaranFile.exe"));
    }

    [Fact]
    public void AMovedAppRepointsTheLoginItemButNeverEnablesOne()
    {
        var reg = new MemoryRegistry(); var a = Path.Combine(Path.GetTempPath(), "a", "PutaranFile.exe"); var b = Path.Combine(Path.GetTempPath(), "b", "PutaranFile.exe");
        Assert.False(LoginItem.Refresh(reg, b)); Assert.Empty(reg.Values);  // the user never asked for it
        LoginItem.Enable(reg, a);
        Assert.False(LoginItem.Refresh(reg, a));
        Assert.True(LoginItem.Refresh(reg, b));
        Assert.Equal(LoginItem.Command(b), reg.Values.Values.Single());
    }

    // ---- look

    [Fact]
    public void DonutSizeScalesAndEveryAccentHasADistinctColourPerAppearance()
    {
        Assert.True(DonutSize.Kecil.Scale() < DonutSize.Normal.Scale()); Assert.Equal(1, DonutSize.Normal.Scale()); Assert.True(DonutSize.Besar.Scale() > 1);
        var all = Enum.GetValues<AccentChoice>();
        Assert.Equal(all.Length, all.Select(a => a.Rgb(false)).Distinct().Count());
        Assert.Equal(all.Length, all.Select(a => a.Rgb(true)).Distinct().Count());
        Assert.NotEqual(AccentChoice.Navy.Rgb(false), AccentChoice.Navy.Rgb(true));
    }

    // ---- Donut layout per category

    [Fact]
    public void NoOverrideLeavesTheDonutExactlyAsBefore()
    {
        var s = new AppSettings();
        Assert.Equal(SlicePlanner.RawSlices(Side.A, Photo, s).Select(x => x.Id), Ids(Side.A, s));
        Assert.Equal(new[] { "bg-photo", "compress", "convert-png", "convert-webp", "convert-pdf" }, Ids(Side.A, s));
    }

    [Fact]
    public void ReorderingAndHidingApplyPerCategoryAndOnlyThere()
    {
        var s = new AppSettings { Profile = StorageProfile.Full };
        s.Layout.SetOrder(new[] { "convert-webp", "convert-png", "bg-photo" }, DonutCategory.Foto);
        s.Layout.SetHidden("compress", true, DonutCategory.Foto);
        Assert.Equal(new[] { "convert-webp", "convert-png", "bg-photo", "convert-pdf" }, Ids(Side.A, s));  // listed first in that order, the rest keep their place, hidden is gone
        Assert.Equal(new[] { "bg-video", "compress", "convert-gif", "convert-mp3", "convert-mov" }, Ids(Side.A, s, Path.Combine(Preview, "a.mp4")));  // Video is untouched
        Assert.Contains("convert-avif", Ids(Side.B, s));
    }

    [Fact]
    public void AMixedPickIgnoresTheLayout()
    {
        var s = new AppSettings();
        s.Layout.SetHidden("bg-photo", true, DonutCategory.Foto);
        var mixed = new[] { Path.Combine(Preview, "a.jpg"), Path.Combine(Preview, "b.pdf") };
        Assert.Contains("bg-photo", Ids(Side.A, s, mixed));
    }

    [Fact]
    public void AFaceCanNeverBeHiddenEmpty()
    {
        var s = new AppSettings();
        foreach (var id in new[] { "bg-photo", "compress", "convert-png", "convert-webp", "convert-pdf" }) s.Layout.SetHidden(id, true, DonutCategory.Foto);
        Assert.NotEmpty(Ids(Side.A, s));  // everything hidden = back to the full face rather than a Donut that never shows
    }

    [Fact]
    public void ResetCategoryAndResetAllReturnToTheDefault()
    {
        var s = new AppSettings();
        s.Layout.SetHidden("convert-pdf", true, DonutCategory.Foto); s.Layout.SetHidden("convert-gif", true, DonutCategory.Video);
        Assert.True(s.Layout.IsCustomized(DonutCategory.Foto) && s.Layout.IsCustomized(DonutCategory.Video) && !s.Layout.IsDefault());
        s.Layout.Reset(DonutCategory.Foto);
        Assert.False(s.Layout.IsCustomized(DonutCategory.Foto)); Assert.True(s.Layout.IsCustomized(DonutCategory.Video));
        Assert.Contains("convert-pdf", Ids(Side.A, s));
        s.Layout.ResetAll();
        Assert.True(s.Layout.IsDefault());
        s.Layout.SetHidden("x", true, DonutCategory.Foto); s.Layout.SetHidden("x", false, DonutCategory.Foto);
        Assert.True(s.Layout.IsDefault());  // switching it back on leaves no empty override behind
    }

    [Fact]
    public void TheEditorSeesEveryTargetEvenTheOnesTheSampleFileWouldHide()
    {
        var s = new AppSettings();
        var names = DonutCategory.Foto.EditorSlices(Side.A, s).Concat(DonutCategory.Foto.EditorSlices(Side.B, s)).Select(x => x.Id).ToList();
        foreach (var id in new[] { "convert-png", "convert-jpg", "convert-heic", "bg-photo", "compress" }) Assert.Contains(id, names);
        Assert.Equal(names.Count, names.Distinct().Count());
        Assert.Contains("merge", DonutCategory.Pdf.EditorSlices(Side.A, s).Select(x => x.Id));  // only appears for two PDFs, still editable
    }

    [Fact]
    public void TheEditorKeepsHiddenRowsInTheListInTheUsersOrder()
    {
        var s = new AppSettings();
        s.Layout.SetOrder(new[] { "convert-pdf", "compress" }, DonutCategory.Foto); s.Layout.SetHidden("compress", true, DonutCategory.Foto);
        var rows = s.Layout.Ordered(DonutCategory.Foto.EditorSlices(Side.A, s), DonutCategory.Foto).Select(x => x.Id).ToList();
        Assert.Equal(new[] { "convert-pdf", "compress" }, rows.Take(2)); Assert.Contains("bg-photo", rows);  // hidden "compress" is still a row, switched off
    }

    [Fact]
    public void LayoutKeepsWorkingWhenAdaptiveRankingMovesAFormatToAnotherSide()
    {
        var s = new AppSettings();
        s.Layout.SetHidden("convert-avif", true, DonutCategory.Foto);  // lives on Side B by default
        for (var i = 0; i < 5; i++) s.Usage.Record(FileClass.Photo, "avif");  // now a favourite: climbs onto Side A
        Assert.DoesNotContain("convert-avif", Ids(Side.A, s)); Assert.DoesNotContain("convert-avif", Ids(Side.B, s));
    }

    [Fact]
    public void EachFileClassBelongsToExactlyOneCategory()
    {
        foreach (var c in Enum.GetValues<FileClass>()) Assert.Equal(1, Enum.GetValues<DonutCategory>().Count(k => k.Classes().Contains(c)));
        Assert.Equal(DonutCategory.Dokumen, FileClass.Spreadsheet.CategoryOf()); Assert.Equal(DonutCategory.Arsip, FileClass.Archive.CategoryOf());
        Assert.Equal(new[] { "Foto", "Video", "PDF", "Dokumen", "Audio", "Arsip" }, Enum.GetValues<DonutCategory>().Select(c => c.Title()));
    }
}
