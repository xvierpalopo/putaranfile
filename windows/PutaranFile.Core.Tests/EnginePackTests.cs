using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>Remove BG is offered only where the chosen pack AND an installed engine allow it (the same cases as EnginePackTests.swift).</summary>
public class EnginePackTests
{
    static List<string> Titles(StorageProfile p, InstalledEngines on, params string[] files) =>
        SlicePlanner.Slices(Side.A, files, new AppSettings { Profile = p }, RemoveBgAccess.Resolve(p, on)).Select(s => s.Title).ToList();
    static bool HasBg(string file, StorageProfile p, InstalledEngines on) => Titles(p, on, file).Contains("Remove BG");

    [Theory]
    [InlineData(StorageProfile.Core, false, false)] [InlineData(StorageProfile.Photo, true, false)] [InlineData(StorageProfile.Full, true, true)]
    public void EveryPackTimesEveryKindOfFile(StorageProfile p, bool photo, bool video)
    {
        Assert.Equal(photo, HasBg("a.jpg", p, InstalledEngines.All)); Assert.Equal(video, HasBg("a.mp4", p, InstalledEngines.All));
        Assert.Equal(new RemoveBgAccess(photo, video), RemoveBgAccess.Tier(p));
    }

    [Fact]
    public void AnEngineThatIsNotInstalledIsNeverOffered()
    {
        Assert.False(HasBg("a.jpg", StorageProfile.Photo, default));
        Assert.False(HasBg("a.mp4", StorageProfile.Full, new(true, false))); Assert.True(HasBg("a.jpg", StorageProfile.Full, new(true, false)));
        Assert.False(HasBg("a.mp4", StorageProfile.Photo, InstalledEngines.All));  // files on disk do not bring it back into a smaller pack
    }

    [Fact]
    public void TheOtherSlicesKeepTheirPlace()
    {
        Assert.Equal(new[] { "Kompres", "PNG", "WEBP", "PDF" }, Titles(StorageProfile.Core, InstalledEngines.All, "a.jpg"));
        Assert.Equal(new[] { "Kompres", "GIF", "MP3", "MOV" }, Titles(StorageProfile.Photo, InstalledEngines.All, "a.mp4"));
        Assert.Equal(new[] { "BG Foto", "Kompres ZIP" }, Titles(StorageProfile.Photo, InstalledEngines.All, "a.jpg", "b.mp4"));
        Assert.Equal(new[] { "Kompres ZIP" }, Titles(StorageProfile.Core, InstalledEngines.All, "a.jpg", "b.mp4"));
    }

    [Fact]
    public void TheDonutEditorStillListsEverySlice()
    {
        var core = new AppSettings { Profile = StorageProfile.Core };
        Assert.Contains(DonutCategory.Foto.EditorSlices(Side.A, core), s => s.Id == "bg-photo"); Assert.Contains(DonutCategory.Video.EditorSlices(Side.A, core), s => s.Id == "bg-video");
    }

    [Fact]
    public void TheReasonIsSaidInWords()
    {
        Assert.Contains("+ Foto & Video", RemoveBgAccess.WhyNot(Media.Video, StorageProfile.Photo, InstalledEngines.All));
        Assert.Contains("+ Remove BG Foto", RemoveBgAccess.WhyNot(Media.Photo, StorageProfile.Core, InstalledEngines.All));
        Assert.Contains("Siapkan Engine", RemoveBgAccess.WhyNot(Media.Video, StorageProfile.Full, new(true, false)));
        Assert.Null(RemoveBgAccess.WhyNot(Media.Photo, StorageProfile.Photo, InstalledEngines.All));
    }

    [Fact]
    public void InstalledEnginesComeFromWhatIsReallyOnDisk()
    {
        using var t = new TempDir();
        Assert.Equal(default(InstalledEngines), Setup.InstalledEngines(t.Env));
        Fake.Home(t);
        Assert.Equal(InstalledEngines.All, Setup.InstalledEngines(t.Env));
        Directory.Delete(Path.Combine(Runtime.SitePackages(t.Env), "torch"));
        Assert.Equal(new InstalledEngines(true, false), Setup.InstalledEngines(t.Env));  // PyTorch gone: photo still works, video does not
    }
}
