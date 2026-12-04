using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>v0.4.1 gestures: mouse button, Hold-to-Open, drag distance, the global shortcut and the starting side. Defaults, safe loading of older files, and the pure rules the hook applies.</summary>
public class GestureTests
{
    [Fact]
    public void NewGestureSettingsDefaultToTheOldBehaviour()
    {
        var s = new AppSettings();
        Assert.Equal((DragButton.Left, false, 450, 12), (s.DragButton, s.HoldToOpenEnabled, s.HoldToOpenMs, s.DragDistance));
        Assert.False(s.GlobalShortcutEnabled); Assert.Equal("Ctrl+Shift+Space", s.GlobalShortcut); Assert.Equal(Side.A, s.StartSide);
        Assert.Equal(default, s.DragButton);
    }

    [Fact]
    public void AnOlderSettingsFileKeepsItsValuesAndGetsTheDefaultsForTheNewKeys()
    {
        using var t = new TempDir();
        File.WriteAllText(t.Sub("settings.json"), """{ "dragModifier": "alt", "flipKey": "space", "compress": "kuat" }""");
        var s = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((DragModifier.Alt, FlipKey.Space, CompressLevel.Kuat), (s.DragModifier, s.FlipKey, s.Compress));
        Assert.Equal((DragButton.Left, false, 450, 12, false, Side.A), (s.DragButton, s.HoldToOpenEnabled, s.HoldToOpenMs, s.DragDistance, s.GlobalShortcutEnabled, s.StartSide));
    }

    [Fact]
    public void OutOfRangeAndUnknownValuesAreClampedOrDefaultedWithoutResettingTheRest()
    {
        using var t = new TempDir();
        File.WriteAllText(t.Sub("settings.json"), """{ "holdToOpenMs": 5, "dragDistance": 900, "dragButton": "thumb", "startSide": 7, "globalShortcut": "Space", "dragModifier": "ctrl" }""");
        var s = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((250, 40, DragButton.Left, Side.A, "Ctrl+Shift+Space", DragModifier.Ctrl), (s.HoldToOpenMs, s.DragDistance, s.DragButton, s.StartSide, s.GlobalShortcut, s.DragModifier));
        s.HoldToOpenMs = 99999; s.DragDistance = 1;
        Assert.Equal((1000, 8), (s.HoldToOpenMs, s.DragDistance));
    }

    [Fact]
    public void GestureSettingsSurviveASaveAndLoad()
    {
        using var t = new TempDir();
        var s = new AppSettings { DragModifier = DragModifier.None, DragButton = DragButton.Middle, HoldToOpenEnabled = true, HoldToOpenMs = 700, DragDistance = 20, GlobalShortcutEnabled = true, GlobalShortcut = "Ctrl+Shift+K", StartSide = Side.B };
        s.Save(t.Sub("settings.json"));
        var b = AppSettings.Load(t.Sub("settings.json"));
        Assert.Equal((DragModifier.None, DragButton.Middle, true, 700, 20, true, "Ctrl+Shift+K", Side.B), (b.DragModifier, b.DragButton, b.HoldToOpenEnabled, b.HoldToOpenMs, b.DragDistance, b.GlobalShortcutEnabled, b.GlobalShortcut, b.StartSide));
        Assert.Contains("\"dragButton\": \"middle\"", File.ReadAllText(t.Sub("settings.json")));
    }

    [Fact]
    public void NoModifierOnTheLeftButtonNeverOpensTheDonutByItself()
    {
        var s = new AppSettings { DragModifier = DragModifier.None };
        Assert.False(s.Triggers(HeldKeys.None)); Assert.False(s.Triggers(HeldKeys.Shift));  // it would be every file drag
        s.HoldToOpenEnabled = true;
        Assert.True(s.HoldOpens());                                                        // only Hold-to-Open
        s.DragButton = DragButton.Middle;
        Assert.True(s.Triggers(HeldKeys.None));                                            // a middle-button drag is already a deliberate gesture
        s.DragModifier = DragModifier.Shift; s.DragButton = DragButton.Left;
        Assert.True(s.Triggers(HeldKeys.Shift)); Assert.False(s.Triggers(HeldKeys.None));
        s.DragTriggerEnabled = false;
        Assert.False(s.Triggers(HeldKeys.Shift)); Assert.False(s.HoldOpens());            // the master switch turns both drag modes off
    }

    [Fact]
    public void DragDistanceIsEuclideanAndFollowsTheSetting()
    {
        var s = new AppSettings();
        Assert.False(s.DragDistanceReached(8, 8)); Assert.True(s.DragDistanceReached(9, 8)); Assert.True(s.DragDistanceReached(0, -12)); Assert.False(s.DragDistanceReached(0, 11));
        s.DragDistance = 40;
        Assert.False(s.DragDistanceReached(20, 20)); Assert.True(s.DragDistanceReached(29, 29));
    }

    [Fact]
    public void HoldToOpenWaitsForTheConfiguredPause()
    {
        var s = new AppSettings { HoldToOpenEnabled = true };
        Assert.False(s.HoldElapsed(449)); Assert.True(s.HoldElapsed(450));
        s.HoldToOpenMs = 250; Assert.True(s.HoldElapsed(250));
    }

    [Theory]
    [InlineData("Ctrl+Alt+Space", HeldKeys.Control | HeldKeys.Alt, 0x20)]
    [InlineData("shift + k", HeldKeys.Shift, 0x4B)]
    [InlineData("Alt+F9", HeldKeys.Alt, 0x78)]
    [InlineData("Control+Shift+5", HeldKeys.Control | HeldKeys.Shift, 0x35)]
    public void ShortcutsParseAndFormatBack(string text, HeldKeys mods, int vk)
    {
        Assert.True(Shortcut.TryParse(text, out var sc));
        Assert.Equal((mods, vk), (sc.Mods, sc.Vk));
        Assert.True(Shortcut.TryParse(sc.ToString(), out var again)); Assert.Equal(sc, again);
    }

    [Theory]
    [InlineData("")] [InlineData("Space")] [InlineData("Ctrl")] [InlineData("Ctrl+")] [InlineData("Ctrl+Esc")] [InlineData("Win+K")] [InlineData("Ctrl+Alt+Nope")] [InlineData("K+Ctrl")]
    public void ShortcutsNeedAModifierAndABindableKey(string text) => Assert.False(Shortcut.TryParse(text, out _));

    [Fact]
    public void ARecordedKeyIsValidOnlyWithAModifier()
    {
        Assert.Null(Shortcut.From(HeldKeys.None, 0x4B)); Assert.Null(Shortcut.From(HeldKeys.Control, 0x1B)); Assert.Null(Shortcut.From(HeldKeys.Control, 0x11));
        Assert.Equal("Ctrl+K", Shortcut.From(HeldKeys.Control, 0x4B)!.Value.ToString());
        Assert.Equal(2u | 4u | 0x4000u, Shortcut.Default.Win32Modifiers);  // MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT
    }

    [Fact]
    public void OpenWaysListEveryWayTheDonutCanOpen()
    {
        var s = new AppSettings();
        Assert.Equal(new[] { "Shift + seret" }, s.OpenWays());
        s.HoldToOpenEnabled = true; s.GlobalShortcutEnabled = true; s.DragButton = DragButton.Middle;
        Assert.Equal(new[] { "Shift + seret klik tengah", "seret lalu tahan 450 ms", "Ctrl+Shift+Space" }, s.OpenWays());
        s.DragTriggerEnabled = false;
        Assert.Equal(new[] { "Ctrl+Shift+Space" }, s.OpenWays());
    }
}
