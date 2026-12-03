using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

public class ContractTests
{
    [Fact]
    public void DecodesEveryEventOfTheNdjsonContract()
    {
        Assert.Equal(EventKind.Start, JobEvent.Decode("""{"event":"start","job":"photo","input":"a.jpg"}""")!.Kind);
        var p = JobEvent.Decode("""{"event":"progress","stage":"matting","pct":45.5}""")!;
        Assert.Equal(("matting", 45.5), (p.Stage, p.Pct));
        var d = JobEvent.Decode("""{"event":"done","outputs":["C:\\a b\\x.png"],"elapsed_s":12.3}""")!;
        Assert.Equal(new[] { @"C:\a b\x.png" }, d.Outputs);
        var e = JobEvent.Decode("""{"event":"error","code":"E_MODEL_MISSING","message":"missing"}""")!;
        Assert.Equal(("E_MODEL_MISSING", "missing"), (e.Code, e.Message));
        Assert.Equal(EventKind.Cancelled, JobEvent.Decode("""{"event":"cancelled"}""")!.Kind);
        var doc = JobEvent.Decode("""{"event":"doctor","ok":false,"missing":["model x"],"info":{}}""")!;
        Assert.False(doc.Ok); Assert.Equal(new[] { "model x" }, doc.Missing);
    }

    [Fact]
    public void FileeFractionBecomesPercentAndPercentIsClamped()
    {
        Assert.Equal(50, JobEvent.Decode("""{"event":"progress","fraction":0.5}""")!.Pct);
        Assert.Equal(100, JobEvent.Decode("""{"event":"progress","pct":250}""")!.Pct);
    }

    [Theory]
    [InlineData("")] [InlineData("not json")] [InlineData("[1,2]")] [InlineData("""{"hello":1}""")] [InlineData("""{"event":"mystery"}""")] [InlineData("""{"event":"progress"}""")]
    public void AnythingElseIsNotAnEventAndNeverThrows(string line) => Assert.Null(JobEvent.Decode(line));

    [Fact]
    public void PresetWireNamesMatchSmartRembgAndWindowsOffersWebmInsteadOfHevc()
    {
        Assert.Equal(new[] { "webm-alpha", "prores4444", "mp4-greenscreen" }, PresetInfo.Offered.Select(p => p.Wire()));
        Assert.Equal("hevc-alpha", VideoPreset.HevcAlpha.Wire());
        Assert.Equal(("webm", "mov", "mp4"), (VideoPreset.WebmAlpha.Extension(), VideoPreset.ProRes4444.Extension(), VideoPreset.Mp4Green.Extension()));
        Assert.Equal(new[] { "halus", "standar", "ketat" }, Enum.GetValues<EdgeMode>().Select(e => e.Wire()));
        Assert.Equal(new[] { "core", "photo", "full" }, Enum.GetValues<StorageProfile>().Select(e => e.Wire()));  // = smart-rembg setup --profile
    }

    [Fact]
    public void ProfileWordsMatchTheMacApp()
    {
        Assert.Equal(new[] { "Konversi saja", "+ Remove BG Foto", "+ Foto & Video" }, Enum.GetValues<StorageProfile>().Select(p => p.Title()));
        Assert.Equal(new[] { false, true, true }, Enum.GetValues<StorageProfile>().Select(p => p.NeedsPython()));
    }

    [Fact]
    public void FFmpegProgressNeedsTheDurationFirst()
    {
        var f = new FFmpegProgress();
        Assert.Null(f.Event("out_time_us=1000000"));
        Assert.Null(f.Event("  Duration: 00:00:04.00, start: 0.000000, bitrate: 8 kb/s"));
        Assert.Equal(25, f.Event("out_time_us=1000000")!.Pct);
        Assert.Equal(99, f.Event("out_time_us=9000000")!.Pct);  // 100 is the Job finishing
        Assert.Null(f.Event("frame=3"));
    }
}
