using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>Runs a canned script instead of a process: emits events, then waits to be cancelled or finishes.</summary>
sealed class FakeRunner : IJobRunner
{
    readonly Func<Action<JobEvent>, CancellationToken, Task<ProcessOutcome>> _body;
    readonly CancellationTokenSource _cts = new();
    public bool Cancelled => _cts.IsCancellationRequested;
    public FakeRunner(Func<Action<JobEvent>, CancellationToken, Task<ProcessOutcome>> body) => _body = body;
    public void Cancel() => _cts.Cancel();
    public async Task<ProcessOutcome> RunAsync(Action<JobEvent> onEvent)
    {
        try { return await _body(onEvent, _cts.Token); }
        catch (OperationCanceledException) { return new ProcessOutcome(null, true, "", ""); }
    }
}

public class JobCenterTests
{
    static AppSettings S => new();
    static JobCenter Center(Func<Job, OutputPlan, IJobRunner> make, int maxActive = 2) => new(new RecentStore(null), make, maxActive, a => a());

    [Fact]
    public async Task RemoveBgSuccessKeepsProgressMonotonicAndLandsInRecent()
    {
        using var t = new TempDir();
        var src = t.File("a.jpg");
        var pcts = new List<double>();
        JobCenter? c = null;
        c = Center((job, plan) => new FakeRunner((emit, _) =>
        {
            emit(new JobEvent(EventKind.Progress, "mask", 20)); emit(new JobEvent(EventKind.Progress, "matting", 10)); emit(new JobEvent(EventKind.Progress, "matting", 60));
            emit(new JobEvent(EventKind.Done, Outputs: plan.Files));
            return Task.FromResult(new ProcessOutcome(0, false, "", ""));
        }));
        c.Changed += () => { foreach (var j in c.Jobs) pcts.Add(j.Pct); };
        Assert.Empty(c.Submit(new[] { src }, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, S));
        await c.WhenIdle();
        Assert.Equal(pcts.Order().ToList(), pcts.OrderBy(x => x).ToList());
        Assert.DoesNotContain(pcts, p => p > 0 && p < 20);  // 10 after 20 never shows
        var r = Assert.Single(c.Recent);
        Assert.True(r.Ok); Assert.Equal("a.jpg", r.Name); Assert.EndsWith("a_removebg.png", r.Outputs[0]);
    }

    [Fact]
    public async Task ErrorEventAndSilentCrashBothFailWithAReadableReason()
    {
        using var t = new TempDir();
        var c = Center((job, plan) => new FakeRunner((emit, _) =>
        {
            if (job.Input.EndsWith("bad.jpg")) { emit(new JobEvent(EventKind.Error, Code: "E_INPUT", Message: "Gambar tidak bisa dibaca.")); return Task.FromResult(new ProcessOutcome(2, false, "", "")); }
            return Task.FromResult(new ProcessOutcome(1, false, "", "Traceback\nValueError: boom"));  // crashed without an event
        }));
        c.Submit(new[] { t.File("bad.jpg"), t.File("crash.jpg") }, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, S);
        await c.WhenIdle();
        Assert.All(c.Recent, r => Assert.False(r.Ok));
        Assert.Contains(c.Recent, r => r.Detail == "Gambar tidak bisa dibaca.");
        Assert.Contains(c.Recent, r => r.Detail == "ValueError: boom");
    }

    [Fact]
    public async Task CancelStopsTheRunnerRemovesTheJobAndLeavesNoStagingBehind()
    {
        using var t = new TempDir();
        FakeRunner? r = null; string? staging = null;
        var c = Center((job, plan) =>
        {
            staging = plan.Argument;
            return r = new FakeRunner(async (_, ct) => { await Task.Delay(Timeout.Infinite, ct); return new ProcessOutcome(0, false, "", ""); });
        });
        c.Submit(new[] { t.File("a.png") }, JobAction.Convert("webp"), VideoPreset.WebmAlpha, S);
        Assert.True(Directory.Exists(staging));  // the Job works in a hidden staging folder
        c.CancelAll();
        await c.WhenIdle();
        Assert.True(r!.Cancelled);
        Assert.False(Directory.Exists(staging));
        Assert.Empty(c.Recent);  // a cancelled Job is not a failure worth listing
        Assert.Empty(Directory.GetFileSystemEntries(t.Path).Where(e => Path.GetFileName(e).StartsWith(Filee.StagingPrefix)));
    }

    [Fact]
    public async Task ACancelledRemoveBgJobSweepsItsPartialFiles()
    {
        using var t = new TempDir();
        var src = t.File("a.jpg"); string? partial = null;
        var c = Center((job, plan) => new FakeRunner(async (_, ct) =>
        {
            partial = plan.Files[0] + ".partial"; File.WriteAllText(partial, "half");  // what python leaves when it is hard-killed
            await Task.Delay(Timeout.Infinite, ct); return new ProcessOutcome(0, false, "", "");
        }));
        c.Submit(new[] { src }, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, S);
        while (partial is null || !File.Exists(partial)) await Task.Delay(10);
        c.CancelAll(); await c.WhenIdle();
        Assert.False(File.Exists(partial));
    }

    [Fact]
    public async Task AVideoWaitsForTheRunningPhotoAndRunsAlone()
    {
        using var t = new TempDir();
        var started = new List<string>(); var release = new TaskCompletionSource();
        var c = Center((job, plan) => new FakeRunner(async (emit, _) =>
        {
            lock (started) started.Add(Path.GetFileName(job.Input));
            if (job.Input.EndsWith("a.jpg")) await release.Task;
            emit(new JobEvent(EventKind.Done, Outputs: plan.Files)); return new ProcessOutcome(0, false, "", "");
        }));
        c.Submit(new[] { t.File("a.jpg") }, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, S);
        c.Submit(new[] { t.File("v.mov") }, JobAction.RemoveBg(Media.Video), VideoPreset.WebmAlpha, S);
        for (var i = 0; i < 200; i++) { lock (started) if (started.Count > 0) break; await Task.Delay(25); }  // a cold thread pool can be slow
        await Task.Delay(200);  // long enough for a wrongly started video to show up
        lock (started) Assert.Equal(new[] { "a.jpg" }, started);
        release.SetResult();
        await c.WhenIdle();
        Assert.Equal(new[] { "a.jpg", "v.mov" }, started);
    }

    [Fact]
    public async Task FileeResultIsMovedOutOfStagingWithoutReplacingAnything()
    {
        using var t = new TempDir();
        var src = t.File("a.png"); t.File("a.webp", "mine");
        var c = Center((job, plan) => new FakeRunner((_, _) =>
        {
            var made = Path.Combine(plan.Argument, "a.webp"); File.WriteAllText(made, "new");
            var json = $$"""{"target":"webp","converted":1,"files":[{"source":"a.png","state":"done","outputs":[{{System.Text.Json.JsonSerializer.Serialize(made)}}]}]}""";
            return Task.FromResult(new ProcessOutcome(0, false, json, ""));
        }));
        c.Submit(new[] { src }, JobAction.Convert("webp"), VideoPreset.WebmAlpha, S);
        await c.WhenIdle();
        var r = Assert.Single(c.Recent);
        Assert.True(r.Ok); Assert.Equal(t.Sub("a (2).webp"), r.Outputs[0]);
        Assert.Equal("mine", File.ReadAllText(t.Sub("a.webp")));
        Assert.Equal("new", File.ReadAllText(t.Sub("a (2).webp")));
    }

    [Fact]
    public async Task MissingToolFailsTheJobWithAnExplanation()
    {
        using var t = new TempDir();
        var c = Center((_, _) => throw new ToolMissing("filee"));
        c.Submit(new[] { t.File("a.png") }, JobAction.Convert("webp"), VideoPreset.WebmAlpha, S);
        await c.WhenIdle();
        var r = Assert.Single(c.Recent);
        Assert.False(r.Ok); Assert.Contains("filee belum terpasang", r.Detail);
    }

    [Fact]
    public void SkippedFilesAreReturnedNotQueued()
    {
        using var t = new TempDir();
        var c = Center((_, _) => new FakeRunner(async (_, ct) => { await Task.Delay(Timeout.Infinite, ct); return new ProcessOutcome(0, false, "", ""); }));
        var skipped = c.SubmitRemoveBg(new[] { t.File("a.jpg"), t.File("notes.txt"), t.File("m.mov") }, S);
        Assert.Equal(new[] { t.Sub("notes.txt") }, skipped);
        Assert.Equal(2, c.Jobs.Count);
        Assert.Equal(new[] { t.Sub("a.zip") }, c.Submit(new[] { t.File("a.zip") }, JobAction.Merge, VideoPreset.WebmAlpha, S));  // Merge needs 2+ PDFs
        c.CancelAll();
    }

    [Fact]
    public async Task ZipRunsInProcessAndSkipsOurOwnStaging()
    {
        using var t = new TempDir();
        t.File("folder/a.txt", "aaa"); t.File("folder/sub/b.txt", "bbb"); t.File("folder/" + Filee.StagingPrefix + "x/junk.txt");
        var c = new JobCenter(new RecentStore(null), (job, plan) => Sidecar.Runner(job, plan), 2, a => a());
        c.Submit(new[] { t.Sub("folder") }, JobAction.Zip, VideoPreset.WebmAlpha, S);
        await c.WhenIdle();
        var r = Assert.Single(c.Recent);
        Assert.True(r.Ok, r.Detail);
        Assert.Equal(t.Sub("folder.zip"), r.Outputs[0]);
        using var z = System.IO.Compression.ZipFile.OpenRead(r.Outputs[0]);
        Assert.Equal(new[] { "folder/a.txt", "folder/sub/b.txt" }, z.Entries.Select(e => e.FullName).Order());
    }

    [Fact]
    public void RecentKeepsTheLast20AndSurvivesARestart()
    {
        using var t = new TempDir();
        var store = new RecentStore(t.Sub("recent.json"));
        for (var i = 0; i < 25; i++) store.Add(new RecentItem(Guid.NewGuid(), $"f{i}", new[] { "o" }, DateTime.Now, true, null, "x"));
        Assert.Equal(20, store.Items.Count); Assert.Equal("f24", store.Items[0].Name);
        Assert.Equal("f24", new RecentStore(t.Sub("recent.json")).Items[0].Name);
        File.WriteAllText(t.Sub("recent.json"), "{broken");
        Assert.Empty(new RecentStore(t.Sub("recent.json")).Items);  // a corrupt file must not stop the app
    }
}
