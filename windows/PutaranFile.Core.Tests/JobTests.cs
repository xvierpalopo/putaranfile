using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

public class CompressTests
{
    static Job J(string input, JobAction a, CompressLevel l = CompressLevel.Seimbang) => new(input, a, level: l);

    [Fact]
    public void EnginePerAction()
    {
        Assert.Equal(Engine.Rembg, J("a.jpg", JobAction.RemoveBg(Media.Photo)).Engine);
        Assert.Equal(Engine.Filee, J("a.jpg", JobAction.Compress).Engine);
        Assert.Equal(Engine.Filee, J("a.pdf", JobAction.Compress).Engine);
        Assert.Equal(Engine.Ffmpeg, J("a.png", JobAction.Compress).Engine);
        Assert.Equal(Engine.Ffmpeg, J("a.mp4", JobAction.Compress).Engine);
        Assert.Equal(Engine.Ffmpeg, J("a.mp4", JobAction.Convert("720p")).Engine);
        Assert.Equal(Engine.Filee, J("a.mp4", JobAction.Convert("gif")).Engine);
        Assert.Equal(Engine.Filee, new Job(new[] { "a.pdf", "b.pdf" }, JobAction.Merge).Engine);
        Assert.Equal(Engine.Zip, new Job(new[] { "a.pdf", "b.pdf" }, JobAction.Zip).Engine);
    }

    [Theory]
    [InlineData("a.png", true)] [InlineData("a.jpg", true)] [InlineData("a.mp4", true)] [InlineData("a.wav", true)] [InlineData("a.pdf", true)]
    [InlineData("a.gif", false)] [InlineData("a.tiff", false)] [InlineData("a.txt", false)] [InlineData("a.zip", false)]
    public void KompresOnlyWhereThereIsSomethingToShrink(string f, bool yes) => Assert.Equal(yes, Compress.Supports(f));

    [Fact]
    public void LevelsMeanWhatTheGlossarySays()
    {
        Assert.Equal(new[] { 85, 70, 50 }, Enum.GetValues<CompressLevel>().Select(l => l.Quality()));
        Assert.Equal(new[] { 20, 26, 32 }, Enum.GetValues<CompressLevel>().Select(l => l.VideoCrf()));
        Assert.Equal(new[] { "256k", "160k", "96k" }, Enum.GetValues<CompressLevel>().Select(l => l.AudioBitrate()));
        Assert.Equal(new int?[] { null, 256, 64 }, Enum.GetValues<CompressLevel>().Select(l => l.PngColors()));
    }

    [Fact]
    public void FileeArguments()
    {
        Assert.Equal(new[] { "convert", "a b/f.jpg", "--preset", "compress-image", "--quality", "50", "-o", "S", "--json" }, Compress.FileeArguments(J("a b/f.jpg", JobAction.Compress, CompressLevel.Kuat), "S"));
        Assert.Equal(new[] { "convert", "d.pdf", "--preset", "compress-pdf", "-o", "S", "--json" }, Compress.FileeArguments(J("d.pdf", JobAction.Compress), "S"));
        Assert.Equal(new[] { "convert", "a.pdf", "b.pdf", "--preset", "merge-pdf", "-o", "S", "--json" }, Compress.FileeArguments(new Job(new[] { "a.pdf", "b.pdf" }, JobAction.Merge), "S"));
        Assert.Equal(new[] { "convert", "a.png", "--to", "webp", "-o", "S", "--json" }, Compress.FileeArguments(J("a.png", JobAction.Convert("webp")), "S"));
    }

    [Fact]
    public void FfmpegArgumentsPerKind()
    {
        var v = Compress.FfmpegArguments(J("a.mp4", JobAction.Compress, CompressLevel.Kuat), "o.mp4");
        Assert.Contains("32", v); Assert.Contains("copy", v); Assert.Equal("o.mp4", v[^1]);  // audio untouched, CRF of Kuat
        var p720 = Compress.FfmpegArguments(J("a.mp4", JobAction.Convert("720p")), "o.mp4");
        Assert.Contains("scale=-2:'min(720,ih)'", p720);  // never upscales
        Assert.Contains("libmp3lame", Compress.FfmpegArguments(J("a.mp3", JobAction.Compress), "o.mp3"));
        Assert.Contains("aac", Compress.FfmpegArguments(J("a.wav", JobAction.Compress), "o.m4a"));
        Assert.Contains(Compress.FfmpegArguments(J("a.png", JobAction.Compress, CompressLevel.Seimbang), "o.png"), a => a.Contains("max_colors=256"));
        Assert.Contains("mixed", Compress.FfmpegArguments(J("a.png", JobAction.Compress, CompressLevel.Ringan), "o.png"));  // lossless
    }

    [Fact]
    public void OutputNames()
    {
        Assert.Equal("a_compressed.mp4", Compress.OutputName(J("a.mov", JobAction.Compress)));
        Assert.Equal("a_compressed.m4a", Compress.OutputName(J("a.wav", JobAction.Compress)));
        Assert.Equal("a_compressed.jpg", Compress.OutputName(J("a.jpg", JobAction.Compress)));
        Assert.Equal("a_720p.mp4", Compress.OutputName(J("a.mov", JobAction.Convert("720p"))));
        Assert.Equal("a_merged.pdf", Compress.OutputName(new Job(new[] { "a.pdf", "b.pdf" }, JobAction.Merge)));
        Assert.Equal("Arsip.zip", Compress.OutputName(new Job(new[] { "a.pdf", "b.pdf" }, JobAction.Zip)));
    }

    [Fact]
    public void KompresNeverHandsBackSomethingBigger()
    {
        using var t = new TempDir();
        var src = t.File("a.txt", new string('x', 1000)); var big = t.File("big.bin", new string('x', 2000)); var small = t.File("small.bin", "xx");
        var job = J(src, JobAction.Compress);
        Assert.NotNull(Compress.NoGain(job, new[] { big }));
        Assert.Null(Compress.NoGain(job, new[] { small }));
        Assert.Null(Compress.NoGain(J(src, JobAction.Convert("pdf")), new[] { big }));  // only Kompres is held to it
    }
}

public class NamingAndSidecarTests
{
    static readonly string Dir = Path.Combine(Path.GetTempPath(), "pf names");  // a space on purpose
    static string X(string name) => Path.Combine(Dir, name);
    static readonly string Out = Path.Combine(Path.GetTempPath(), "pf out");

    [Fact]
    public void RemoveBgNeverOverwrites()
    {
        var taken = new HashSet<string>();
        var p = OutputNaming.Plan(X("a.jpg"), Media.Photo, VideoPreset.WebmAlpha, null, taken.Contains);
        Assert.Equal(X("a_removebg.png"), p.Files[0]);
        taken.Add(p.Files[0]);
        Assert.Equal(X("a_removebg 2.png"), OutputNaming.Plan(X("a.jpg"), Media.Photo, VideoPreset.WebmAlpha, null, taken.Contains).Files[0]);
        var v = OutputNaming.Plan(X("v.mov"), Media.Video, VideoPreset.WebmAlpha, Out, _ => false);
        Assert.Equal(Path.Combine(Out, "v_removebg_webm_alpha.webm"), v.Files[0]);
        Assert.Equal(Path.Combine(Out, "v_removebg"), v.Argument);  // a stem for video
        Assert.EndsWith("v_removebg_greenscreen.mp4", OutputNaming.Plan(X("v.mov"), Media.Video, VideoPreset.Mp4Green, null, _ => false).Files[0]);
    }

    [Fact]
    public void SmartRembgArgumentsAreExactAndDeviceOnlyWhenNotAuto()
    {
        string[] Args(Job j) => Sidecar.Arguments(j, OutputNaming.Plan(j)).ToArray();
        var photo = new Job(X("a&b %1.jpg"), JobAction.RemoveBg(Media.Photo), edge: EdgeMode.Halus);
        var pa = Args(photo);
        Assert.Equal(new[] { "-P", "-m", "smart_rembg", "photo", X("a&b %1.jpg"), "-o" }, pa.Take(6));  // one argument, special characters untouched
        Assert.Equal(new[] { "--edge-mode", "halus" }, pa.Skip(7));
        var video = new Job(X("v.mov"), JobAction.RemoveBg(Media.Video), VideoPreset.WebmAlpha, device: DeviceMode.Cpu);
        Assert.Equal(new[] { "--format", "webm-alpha", "--edge-mode", "standar", "--device", "cpu" }, Args(video).Skip(7));
        Assert.DoesNotContain("--device", Args(new Job("a.mov", JobAction.RemoveBg(Media.Video))));
    }

    [Fact]
    public void FileeStagingIsHiddenNextToTheDestinationAndNeverTheOutputFolderItself()
    {
        var j = new Job(X("a.png"), JobAction.Convert("webp"), outputDir: Out);
        var plan = OutputNaming.Plan(j);
        Assert.StartsWith(Path.Combine(Out, Filee.StagingPrefix), plan.Argument);
        Assert.Equal(Path.Combine(Out, "a.webp"), plan.Files[0]);  // a guess: filee names its own
    }

    [Fact]
    public void PromoteMovesFinishedResultsWithoutReplacingAnythingAndDropsStaging()
    {
        using var t = new TempDir();
        var dest = t.Sub("dest"); Directory.CreateDirectory(dest);
        File.WriteAllText(Path.Combine(dest, "a.webp"), "mine");
        var staging = Path.Combine(dest, Filee.StagingPrefix + "abc12345"); Directory.CreateDirectory(staging);
        var made = Path.Combine(staging, "a.webp"); File.WriteAllText(made, "new");
        var (moved, err) = Filee.Promote(new[] { made }, staging, dest);
        Assert.Null(err);
        Assert.Equal(Path.Combine(dest, "a (2).webp"), moved.Single());
        Assert.Equal("mine", File.ReadAllText(Path.Combine(dest, "a.webp")));
        Assert.False(Directory.Exists(staging));
    }

    [Fact]
    public void PromoteRefusesOutputsOutsideStagingAndDiscardTouchesOnlyStagingFolders()
    {
        using var t = new TempDir();
        var staging = t.Sub(Filee.StagingPrefix + "1"); Directory.CreateDirectory(staging);
        var outside = t.File("secret.txt");
        var (moved, err) = Filee.Promote(new[] { outside }, staging, t.Sub("dest"));
        Assert.Empty(moved); Assert.NotNull(err); Assert.True(File.Exists(outside));
        var keep = t.Sub("important"); Directory.CreateDirectory(keep);
        Filee.Discard(keep);
        Assert.True(Directory.Exists(keep));  // not a staging folder
    }

    [Fact]
    public void FileeResultJsonDecidesNotTheExitCode()
    {
        var ok = Filee.Event("""noise {"target":"png","converted":1,"files":[{"source":"a.jpg","state":"done","outputs":["S\\a.png"]}]} tail""")!;
        Assert.Equal(EventKind.Done, ok.Kind); Assert.Equal(new[] { @"S\a.png" }, ok.Outputs);
        var bad = Filee.Event("""{"files":[{"source":"a.jpg","state":"failed","error":"unsupported"}]}""")!;
        Assert.Equal(("E_CONVERT", "unsupported"), (bad.Code, bad.Message));
        Assert.Null(Filee.Event("no document"));
    }

    [Fact]
    public void SchedulerRunsAVideoAloneAndAtMostTwoOtherwise()
    {
        Job P() => new("a.jpg", JobAction.RemoveBg(Media.Photo)); Job V() => new("a.mov", JobAction.RemoveBg(Media.Video));
        Assert.Null(Scheduler.NextToStart(new List<Job>(), new List<Job>()));
        Assert.NotNull(Scheduler.NextToStart(new[] { P() }, new[] { P() }));
        Assert.Null(Scheduler.NextToStart(new[] { P() }, new[] { P(), P() }));
        Assert.Null(Scheduler.NextToStart(new[] { V() }, new[] { P() }));
        Assert.NotNull(Scheduler.NextToStart(new[] { V() }, new List<Job>()));
        var running = P(); running.State = JobState.Running;
        var rv = V(); rv.State = JobState.Running;
        Assert.Null(Scheduler.NextToStart(new[] { P() }, new[] { rv }));
    }
}
