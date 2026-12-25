using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

public class CatalogTests
{
    static readonly AppSettings S = new() { Profile = StorageProfile.Full };  // the pack that offers everything; the smaller ones are EnginePackTests

    [Theory]
    [InlineData("a.JPG", FileClass.Photo)] [InlineData("clip.mkv", FileClass.Video)] [InlineData("song.flac", FileClass.Audio)] [InlineData("x.pdf", FileClass.Pdf)]
    [InlineData("n.md", FileClass.Text)] [InlineData("backup.tar.gz", FileClass.Archive)] [InlineData("report.docx", FileClass.Document)]
    public void ClassifiesByExtension(string f, FileClass c) => Assert.Equal(c, FileClasses.Of(f));

    [Theory] [InlineData("a.doc")] [InlineData("a.rtf")] [InlineData("a.odt")] [InlineData("noext")]
    public void FormatsWithoutABuiltInTargetGetNoDonut(string f)
    {
        Assert.Null(FileClasses.Of(f));
        Assert.Empty(SlicePlanner.Slices(Side.A, new[] { f }, S)); Assert.Empty(SlicePlanner.Slices(Side.B, new[] { f }, S));
    }

    [Fact]
    public void FormatNamesFollowFilee()
    {
        Assert.Equal("jpg", FileClasses.Format("a.jpeg")); Assert.Equal("tgz", FileClasses.Format(@"C:\x\a.TAR.GZ")); Assert.Equal("html", FileClasses.Format("a.htm"));
    }

    [Fact]
    public void PhotoSideAIsRemoveBgKompresThenTheCuratedConversionsWithoutItsOwnFormat()
    {
        var a = SlicePlanner.Slices(Side.A, new[] { @"C:\f\foto.jpg" }, S);
        Assert.Equal(new[] { "Remove BG", "Kompres", "PNG", "WEBP", "PDF" }, a.Select(s => s.Title));  // its own format (JPG) left out
        Assert.Equal(new[] { "AVIF", "ICO", "TIFF", "HEIC", "BMP", "GIF" }, SlicePlanner.Slices(Side.B, new[] { @"C:\f\foto.jpg" }, S).Select(s => s.Title));
        Assert.Equal(JobAction.RemoveBg(Media.Photo), a[0].Action);
        Assert.Equal("Ketajaman: Standar", a[0].Detail);
    }

    [Fact]
    public void AutoExcludeCoversEveryClass()
    {
        foreach (var (c, t) in FormatCatalog.All)
            Assert.DoesNotContain(t, FormatCatalog.Targets(c, t).A.Concat(FormatCatalog.Targets(c, t).B));
    }

    [Fact]
    public void AdaptiveRankingMovesTheMostChosenTargetIntoSideAKeepingItsSize()
    {
        var u = new FormatUsage();
        var before = FormatCatalog.Targets(FileClass.Photo, "png", u);
        for (var i = 0; i < 3; i++) u.Record(FileClass.Photo, "bmp");
        var after = FormatCatalog.Targets(FileClass.Photo, "png", u);
        Assert.Equal("bmp", after.A[0]);
        Assert.Equal(before.A.Length, after.A.Length);
        Assert.Equal(before.A.Concat(before.B).Order(), after.A.Concat(after.B).Order());  // nothing lost, only reordered
    }

    [Fact]
    public void VideoPinsAndPdfMerge()
    {
        var v = SlicePlanner.Slices(Side.A, new[] { "a.mp4" }, S);
        Assert.Equal(new[] { "Remove BG", "Kompres" }, v.Take(2).Select(s => s.Title));
        Assert.Equal("Format: WebM Alpha", v[0].Detail);  // Windows default
        var pdfs = SlicePlanner.Slices(Side.A, new[] { "a.pdf", "b.pdf" }, S);
        Assert.Contains(pdfs, s => s.Action.Kind == ActionKind.Merge);
        Assert.DoesNotContain(SlicePlanner.Slices(Side.A, new[] { "a.pdf" }, S), s => s.Action.Kind == ActionKind.Merge);
    }

    [Fact]
    public void MixedSelectionsGetWhatAppliesToAll()
    {
        var mixed = SlicePlanner.Slices(Side.A, new[] { "a.jpg", "b.mp4", "c.txt" }, S);
        Assert.Equal(new[] { "BG Foto", "BG Video", "Kompres ZIP" }, mixed.Select(s => s.Title));
        Assert.Empty(SlicePlanner.Slices(Side.B, new[] { "a.jpg", "b.mp4" }, S));
        // one lone file of an unknown kind: nothing
        Assert.Empty(SlicePlanner.Slices(Side.A, new[] { "x.dat" }, S));
        using var t = new TempDir();
        Assert.Contains(SlicePlanner.Slices(Side.A, new[] { t.Path }, S), s => s.Action.Kind == ActionKind.Zip);  // a folder
    }

    [Fact]
    public void RingGetsRoomierWithMoreSlices()
    {
        Assert.True(DonutGeometry.Radii(1).Outer < DonutGeometry.Radii(6).Outer);
        Assert.Equal(DonutGeometry.Radii(6), DonutGeometry.Radii(9));
    }
}
