using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>A local HTTP server with Range support (and an optional stall), standing in for GitHub.</summary>
sealed class Server : IDisposable
{
    readonly HttpListener _l = new();
    readonly CancellationTokenSource _stop = new();
    public string Url { get; }
    public List<string?> Ranges { get; } = new();

    public Server(byte[] data, bool stallAfter1000 = false)
    {
        var port = ((IPEndPoint)new Func<EndPoint>(() => { var s = new TcpListener(IPAddress.Loopback, 0); s.Start(); var e = s.LocalEndpoint; s.Stop(); return e; })()).Port;
        Url = $"http://127.0.0.1:{port}/f.zip";
        _l.Prefixes.Add($"http://127.0.0.1:{port}/"); _l.Start();
        _ = Task.Run(async () =>
        {
            while (!_stop.IsCancellationRequested)
            {
                HttpListenerContext c;
                try { c = await _l.GetContextAsync(); } catch (Exception) { return; }
                var range = c.Request.Headers["Range"]; lock (Ranges) Ranges.Add(range);
                var start = range is { } r && r.StartsWith("bytes=") ? long.Parse(r[6..].TrimEnd('-')) : 0;
                c.Response.StatusCode = start > 0 ? 206 : 200;
                var body = data.AsMemory((int)start);
                c.Response.ContentLength64 = body.Length;
                try
                {
                    if (stallAfter1000) { await c.Response.OutputStream.WriteAsync(body[..1000]); await c.Response.OutputStream.FlushAsync(); await Task.Delay(Timeout.Infinite, _stop.Token); }
                    else await c.Response.OutputStream.WriteAsync(body);
                    c.Response.Close();
                }
                catch (Exception) { }
            }
        });
    }

    public void Dispose() { _stop.Cancel(); try { _l.Close(); } catch (Exception) { } }
}

public class SetupTests
{
    static byte[] ZipOf(params (string Name, string Text)[] entries)
    {
        var ms = new MemoryStream();
        using (var z = new ZipArchive(ms, ZipArchiveMode.Create, true)) foreach (var (n, t) in entries) { using var w = new StreamWriter(z.CreateEntry(n).Open()); w.Write(t); }
        return ms.ToArray();
    }
    static string Sha(byte[] b) => Convert.ToHexString(SHA256.HashData(b)).ToLowerInvariant();
    static HardwareInfo Cpu(DeviceMode _) => new("cpu", "test", Array.Empty<Gpu>());
    static byte[] GoodZip() => ZipOf((Runtime.Exe("filee-cli"), "x"), ("Filee.dll", "dll"), ("Filee.pdb", "symbols"), ("FileeExplorerMenu.msix", "pkg"), ("cli/filee.cmd", "@echo"));

    static SetupRunner Runner(TempDir t, byte[] zip, string url, string? sha = null) =>
        new(t.Env, new FileeSource(url, sha ?? Sha(zip), zip.Length), hardware: Cpu);

    [Fact]
    public async Task InstallsFileeOnlyAfterTheChecksumMatchesAndKeepsNoLeftovers()
    {
        using var t = new TempDir(); var zip = GoodZip(); using var srv = new Server(zip);
        var steps = new List<double>();
        await Runner(t, zip, srv.Url).RunAsync(StorageProfile.Core, (p, _) => steps.Add(p));
        var home = Runtime.Home(t.Env);
        Assert.True(File.Exists(Path.Combine(home, "filee", Runtime.Exe("filee-cli"))));
        Assert.True(File.Exists(Path.Combine(home, "filee", "Filee.dll")) && File.Exists(Path.Combine(home, "filee", "cli", "filee.cmd")));
        Assert.False(File.Exists(Path.Combine(home, "filee", "Filee.pdb")));  // debug symbols and the Explorer-menu package are never installed
        Assert.False(File.Exists(Path.Combine(home, "filee", "FileeExplorerMenu.msix")));
        Assert.False(Directory.Exists(Path.Combine(home, ".downloads")));  // the .part / zip / staging are gone
        Assert.Equal(1, steps[^1]); Assert.Equal(steps.Order(), steps);
        Assert.True(Setup.Status(StorageProfile.Core, t.Env).IsOk(EnginePart.Filee));
    }

    [Fact]
    public async Task AWrongChecksumIsRejectedAndTheDownloadDiscarded()
    {
        using var t = new TempDir(); var zip = GoodZip(); using var srv = new Server(zip);
        var ex = await Assert.ThrowsAsync<SetupException>(() => Runner(t, zip, srv.Url, new string('0', 64)).RunAsync(StorageProfile.Core, (_, _) => { }));
        Assert.Contains("SHA256", ex.Message);
        Assert.False(Directory.Exists(Path.Combine(Runtime.Home(t.Env), "filee")));
        Assert.False(File.Exists(Path.Combine(Runtime.Home(t.Env), ".downloads", "filee.zip.part")));
    }

    [Fact]
    public async Task ResumesAPartialDownloadWithARangeRequest()
    {
        using var t = new TempDir(); var zip = GoodZip(); using var srv = new Server(zip);
        var part = t.Sub("home", ".downloads", "filee.zip.part"); Directory.CreateDirectory(Path.GetDirectoryName(part)!);
        File.WriteAllBytes(part, zip[..(zip.Length / 2)]);
        await Runner(t, zip, srv.Url).RunAsync(StorageProfile.Core, (_, _) => { });
        Assert.Equal($"bytes={zip.Length / 2}-", srv.Ranges.Single());
        Assert.True(File.Exists(Path.Combine(Runtime.Home(t.Env), "filee", Runtime.Exe("filee-cli"))));
    }

    [Fact]
    public async Task AnArchiveEntryThatEscapesTheFolderIsRefused()
    {
        using var t = new TempDir(); var zip = ZipOf((Runtime.Exe("filee-cli"), "x"), ("../../evil.txt", "boom")); using var srv = new Server(zip);
        await Assert.ThrowsAsync<SetupException>(() => Runner(t, zip, srv.Url).RunAsync(StorageProfile.Core, (_, _) => { }));
        Assert.Empty(Directory.GetFiles(t.Path, "evil.txt", SearchOption.AllDirectories));
        Assert.False(Directory.Exists(Path.Combine(Runtime.Home(t.Env), "filee")));
    }

    [Fact]
    public async Task CancelStopsTheDownloadAndKeepsOnlyTheResumablePart()
    {
        using var t = new TempDir(); var zip = GoodZip(); using var srv = new Server(zip, stallAfter1000: true);
        using var cts = new CancellationTokenSource(600);
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => Runner(t, zip, srv.Url).RunAsync(StorageProfile.Core, (_, _) => { }, cts.Token));
        var home = Runtime.Home(t.Env);
        Assert.False(Directory.Exists(Path.Combine(home, "filee")));  // never a half-installed piece that looks complete
        Assert.False(Setup.Status(StorageProfile.Core, t.Env).IsOk(EnginePart.Filee));
    }

    [Fact]
    public void StatusPerProfile()
    {
        using var t = new TempDir(); Fake.Home(t);
        Assert.Equal(new[] { EnginePart.Filee, EnginePart.Ffmpeg, EnginePart.Python, EnginePart.Engine, EnginePart.Models }, Setup.Status(StorageProfile.Photo, t.Env).Items.Select(i => i.Part));
        Assert.Equal(StorageProfile.Full, Setup.InstalledProfile(t.Env));
        // take MatAnyone and torch away: photo is still complete, full is not
        Directory.Delete(Path.Combine(Runtime.Rembg(t.Env), "vendor"), true);
        Directory.Delete(Path.Combine(Runtime.SitePackages(t.Env), "torch"), true);
        Directory.Delete(Path.Combine(Runtime.Rembg(t.Env), "models", "matanyone"), true);
        Assert.True(Setup.EngineReady(StorageProfile.Photo, t.Env) && Setup.ModelsReady(StorageProfile.Photo, t.Env));
        Assert.False(Setup.EngineReady(StorageProfile.Full, t.Env) || Setup.ModelsReady(StorageProfile.Full, t.Env));
        Assert.Equal(StorageProfile.Photo, Setup.InstalledProfile(t.Env));
    }

    [Fact]
    public void AShortModelFileIsNotReady()
    {
        using var t = new TempDir(); Fake.Home(t, video: false);
        Assert.True(Setup.ModelsReady(StorageProfile.Photo, t.Env));
        File.WriteAllBytes(Path.Combine(Runtime.Rembg(t.Env), "models", "BiRefNet-general.onnx"), new byte[10]);
        Assert.False(Setup.ModelsReady(StorageProfile.Photo, t.Env));
    }

    [Fact]
    public void ModelListsMatchTheCli()
    {
        Assert.Empty(Setup.Models(StorageProfile.Core));
        Assert.Equal(new[] { "BiRefNet-general.onnx" }, Setup.Models(StorageProfile.Photo).Select(m => m.Path));
        Assert.Equal(3, Setup.Models(StorageProfile.Full).Length);
        Assert.Equal(58, Setup.MatAnyoneFiles.Length); Assert.Equal(40, Setup.MatAnyoneCommit.Length);
        Assert.Contains("LICENSE", Setup.MatAnyoneFiles);  // the S-Lab licence text travels with it
    }

    [Fact]
    public void CopiesTheBundledScriptsWithoutBytecodeAndNeverWritesThroughALink()
    {
        using var t = new TempDir();
        t.File("app/smart-rembg/smart_rembg/cli.py"); t.File("app/smart-rembg/smart_rembg/__pycache__/cli.pyc");
        t.File("app/smart-rembg/requirements.photo.lock.txt"); t.File("app/smart-rembg/requirements.video.lock.txt");
        var r = new SetupRunner(t.Env, scripts: t.Sub("app", "smart-rembg"), hardware: Cpu);
        r.SyncScripts();
        var rembg = Runtime.Rembg(t.Env);
        Assert.True(File.Exists(Path.Combine(rembg, "smart_rembg", "cli.py")));
        Assert.False(Directory.Exists(Path.Combine(rembg, "smart_rembg", "__pycache__")));
        Assert.True(File.Exists(Path.Combine(rembg, "requirements.photo.lock.txt")) && File.Exists(Path.Combine(rembg, "requirements.video.lock.txt")));

        // a developer's linked checkout is left alone
        var dev = t.Sub("dev"); Directory.CreateDirectory(dev);
        var t2 = new TempDir();
        try
        {
            Directory.CreateDirectory(Runtime.Home(t2.Env));
            Directory.CreateSymbolicLink(Runtime.Rembg(t2.Env), dev);
            new SetupRunner(t2.Env, scripts: t.Sub("app", "smart-rembg"), hardware: Cpu).SyncScripts();
            Assert.Empty(Directory.GetFileSystemEntries(dev));
        }
        catch (IOException) { /* creating links needs a privilege on Windows without Developer Mode: the guard is covered below */ }
        catch (UnauthorizedAccessException) { }
        finally { t2.Dispose(); }
    }

    [Fact]
    public void MissingBundledScriptsIsAnExplainedError()
    {
        using var t = new TempDir();
        Assert.Contains("Skrip mesin", Assert.Throws<SetupException>(() => new SetupRunner(t.Env, scripts: t.Sub("nothing"), hardware: Cpu).SyncScripts()).Message);
    }
}

public class StorageTests
{
    [Fact]
    public void CountsEachPartAndRemovesVideoWithoutTouchingPhoto()
    {
        using var t = new TempDir(); Fake.Home(t);
        var env = t.Env; var site = Runtime.SitePackages(env); var rembg = Runtime.Rembg(env);
        foreach (var (n, bytes) in new[] { ("torch", 5000), ("torch-2.7.1.dist-info", 10), ("numpy", 3000), ("sympy", 700), ("onnxruntime-1.32.0.dist-info", 5) })
            Fake.Touch(Path.Combine(site, n, "f"), bytes);
        Fake.Touch(Path.Combine(rembg, "vendor", "MatAnyone", "matanyone", "m.py"), 400);
        var u = Storage.Usage(env);
        Assert.Equal(972_666_916, u.PhotoModel);
        Assert.True(u.Video >= 141_199_924 + 5000 + 700 + 400);
        Assert.Equal(u.Filee + u.PhotoModel + u.Engine + u.Video, u.Total);
        Assert.True(u.Engine >= 3000);

        Storage.RemoveVideo(env);
        Assert.False(Directory.Exists(Path.Combine(site, "torch")) || Directory.Exists(Path.Combine(rembg, "vendor", "MatAnyone")) || Directory.Exists(Path.Combine(rembg, "models", "matanyone")));
        Assert.True(Directory.Exists(Path.Combine(site, "numpy")));  // photo survives
        Assert.True(Setup.EngineReady(StorageProfile.Photo, env) && Setup.ModelsReady(StorageProfile.Photo, env));

        Storage.RemoveAi(env);
        Assert.False(Directory.Exists(Path.Combine(rembg, ".venv")));
        Assert.True(File.Exists(Runtime.FileeCli(env)));  // filee stays: conversions keep working
        Assert.True(Setup.Status(StorageProfile.Core, env).IsOk(EnginePart.Filee));
    }

    [Fact]
    public void NeverDeletesThroughALinkedCheckout()
    {
        using var t = new TempDir();
        var dev = t.Sub("dev", "smart-rembg"); Fake.Touch(Path.Combine(dev, ".venv", "keep"), 10);
        var home = t.Sub("home"); Directory.CreateDirectory(home);
        try { Directory.CreateSymbolicLink(Path.Combine(home, "smart-rembg"), dev); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; }  // Windows without the link privilege
        Assert.Throws<SetupException>(() => Storage.RemoveAi(t.Env));
        Assert.Throws<SetupException>(() => Storage.RemoveVideo(t.Env));
        Assert.True(File.Exists(Path.Combine(dev, ".venv", "keep")));
    }

    [Fact]
    public void RefusesAPathOutsideTheRuntimeHome()
    {
        using var t = new TempDir();
        var victim = t.File("victim"); var home = t.Sub("home"); Directory.CreateDirectory(home);
        Assert.Throws<SetupException>(() => Storage.GuardedRemove(new[] { victim }, home));
        Assert.True(File.Exists(victim));
    }
}

/// <summary>Real downloads, real pip, real models: <c>PUTARANFILE_E2E=1</c>. CI runs it on a Windows runner (filee zip + BiRefNet + pip + torch); it also measures the disk each profile takes.
/// One long test on purpose: the stages depend on each other and an installation is too slow to repeat.</summary>
// one at a time: ProcessRunner.TerminateAll() cancels every active runner of the process, including another test's
[Collection("Processes")]
public class WindowsE2E
{
    readonly Xunit.Abstractions.ITestOutputHelper _out;
    public WindowsE2E(Xunit.Abstractions.ITestOutputHelper o) => _out = o;

    static string Scripts => Path.GetDirectoryName(HardwareTests.FindRepoFile("tools/smart-rembg/requirements.photo.lock.txt"))!;

    void Say(string line)
    {
        _out.WriteLine(line); Console.Error.WriteLine(line);
        if (Environment.GetEnvironmentVariable("PUTARANFILE_E2E_REPORT") is { Length: > 0 } f) File.AppendAllText(f, line + Environment.NewLine);
    }

    string Footprint(string label, TempDir t)
    {
        var u = Storage.Usage(t.Env); var all = SetupRunner.DirSize(Runtime.Home(t.Env));
        var line = $"FOOTPRINT {label}: total={all / 1e6:0} MB  filee={u.Filee / 1e6:0} MB  photo-model={u.PhotoModel / 1e6:0} MB  python-engine={u.Engine / 1e6:0} MB  video-module={u.Video / 1e6:0} MB  (.downloads left: {Directory.Exists(Path.Combine(Runtime.Home(t.Env), ".downloads"))})";
        Say(line); return line;
    }

    static async Task<ProcessOutcome> Run(string exe, IEnumerable<string> args, Env env)
    {
        var e = Runtime.Environment_(env); e["PYTHONPATH"] = Runtime.Rembg(env);
        return await new ProcessRunner(exe, args, e, captureStdout: true).RunAsync(_ => { });
    }

    static async Task<JobEvent> Doctor(TempDir t, string profile)
    {
        var o = await Run(Runtime.VenvPython(t.Env), new[] { "-P", "-m", "smart_rembg", "doctor", "--profile", profile }, t.Env);
        return o.Stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => JobEvent.Decode(l.Trim())).First(e => e?.Kind == EventKind.Doctor)!;
    }

    static async Task<JobCenter.Result> Job(TempDir t, string file, Media media, VideoPreset preset, TimeSpan timeout)
    {
        var jobs = new JobCenter(new RecentStore(null), (j, p) => Sidecar.Runner(j, p, t.Env), 2, a => a());
        jobs.Submit(new[] { file }, JobAction.RemoveBg(media), preset, new AppSettings { Video = preset });
        await jobs.WhenIdle(timeout);
        var r = jobs.Recent[0];
        return new JobCenter.Result(r.Ok, r.Detail, r.Outputs);
    }

    [E2EFact]
    public async Task CoreThenPhotoThenFullProfilesWorkOnThisMachine()
    {
        using var t = new TempDir();
        Say($"hardware: {Hardware.Detect().Vendor} / {Hardware.Detect().Name}");
        var runner = new SetupRunner(t.Env, scripts: Scripts);
        double last = -1;
        void Progress(double p, string l) { if (p - last >= 0.2) { last = p; Say($"  {p:P0} {l}"); } }

        // --- core: filee only
        await runner.RunAsync(StorageProfile.Core, Progress);
        Assert.True(Setup.Status(StorageProfile.Core, t.Env).IsOk(EnginePart.Filee));
        Footprint("core", t);

        // --- photo: venv + ONNX Runtime + BiRefNet, no PyTorch
        last = -1;
        await runner.RunAsync(StorageProfile.Photo, Progress);
        var st = Setup.Status(StorageProfile.Photo, t.Env);
        Assert.True(st.Ready, string.Join("; ", st.Items.Select(i => $"{i.Part}:{i.Ok}")));
        Assert.False(Directory.Exists(Path.Combine(Runtime.SitePackages(t.Env), "torch")), "photo must not install PyTorch");
        Assert.False(Directory.Exists(Path.Combine(Runtime.Home(t.Env), ".downloads")));
        Footprint("photo", t);
        var d = await Doctor(t, "photo"); Say("doctor photo: " + (d.Ok ? "ok" : string.Join(", ", d.Missing!)));
        Assert.True(d.Ok, string.Join(", ", d.Missing ?? Array.Empty<string>()));
        var hw = await Run(Runtime.VenvPython(t.Env), new[] { "-P", "-m", "smart_rembg", "--detect-hardware" }, t.Env); Say("detect-hardware: " + hw.Stdout.Trim());

        // a synthetic photo (a red disc on white) through the real sidecar
        var src = Path.Combine(t.Path, "disc.png");
        var make = await Run(Runtime.VenvPython(t.Env), new[] { "-P", "-c", $"from PIL import Image, ImageDraw; im=Image.new('RGB',(320,320),'white'); ImageDraw.Draw(im).ellipse((60,60,260,260),fill=(200,20,20)); im.save(r'{src}')" }, t.Env);
        Assert.Equal(0, make.ExitCode);
        var photo = await Job(t, src, Media.Photo, VideoPreset.WebmAlpha, TimeSpan.FromMinutes(5));
        Assert.True(photo.Ok, photo.Detail);
        var png = File.ReadAllBytes(photo.Outputs[0]);
        Assert.Equal(6, png[25]);  // PNG colour type 6 = RGBA
        Say($"photo job ok: {Path.GetFileName(photo.Outputs[0])} ({png.Length} bytes, RGBA)");

        // --- full: upgrade in place (CPU wheel of PyTorch unless an NVIDIA GPU is here), MatAnyone
        last = -1;
        await runner.RunAsync(StorageProfile.Full, Progress);
        Assert.True(Setup.Status(StorageProfile.Full, t.Env).Ready);
        Footprint("full", t);
        var df = await Doctor(t, "full"); Say("doctor full: " + (df.Ok ? "ok" : string.Join(", ", df.Missing!)));
        Assert.True(df.Ok, string.Join(", ", df.Missing ?? Array.Empty<string>()));

        // a one-second 160x160 clip through MatAnyone on this CPU, as WebM with alpha
        var clip = Path.Combine(t.Path, "clip.mp4");
        var ff = Runtime.Ffmpeg(t.Env)!;
        var mk = await Run(ff, new[] { "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=white:s=160x160:r=10:d=1", "-vf", "drawbox=x=40:y=40:w=80:h=80:color=red:t=fill", "-pix_fmt", "yuv420p", clip }, t.Env);
        Assert.Equal(0, mk.ExitCode);
        var video = await Job(t, clip, Media.Video, VideoPreset.WebmAlpha, TimeSpan.FromMinutes(20));
        Assert.True(video.Ok, video.Detail);
        Assert.EndsWith("_webm_alpha.webm", video.Outputs[0]);
        var probe = await Run(Path.Combine(Path.GetDirectoryName(ff)!, Runtime.Exe("ffprobe")), new[] { "-v", "error", "-show_streams", "-of", "default=nw=1", video.Outputs[0] }, t.Env);
        Say("webm probe: " + string.Join(" ", probe.Stdout.Split('\n').Where(l => l.StartsWith("codec_name") || l.StartsWith("TAG:alpha_mode") || l.StartsWith("pix_fmt"))));
        Assert.Contains("codec_name=vp9", probe.Stdout); Assert.Contains("alpha_mode=1", probe.Stdout);

        // --- cancel: a running video job dies with its whole tree (python + ffmpeg), nothing left behind
        var jobs = new JobCenter(new RecentStore(null), (j, p) => Sidecar.Runner(j, p, t.Env), 2, a => a());
        jobs.Submit(new[] { clip }, JobAction.RemoveBg(Media.Video), VideoPreset.Mp4Green, new AppSettings { Video = VideoPreset.Mp4Green });
        for (var i = 0; i < 600 && !jobs.Jobs.Any(j => j.Pct >= 10); i++) await Task.Delay(100);
        Assert.Contains(jobs.Jobs, j => j.Pct >= 10);
        jobs.CancelAll();
        await jobs.WhenIdle(TimeSpan.FromSeconds(30));
        await Task.Delay(1500);
        var venv = Path.GetFullPath(Path.Combine(Runtime.Rembg(t.Env), ".venv"));
        var left = System.Diagnostics.Process.GetProcessesByName("python").Count(p => { try { return p.MainModule?.FileName?.StartsWith(venv, StringComparison.OrdinalIgnoreCase) == true; } catch { return false; } })
                   + System.Diagnostics.Process.GetProcessesByName("ffmpeg").Length;
        Say($"after cancel: {left} python/ffmpeg process(es) left, partial files: {Directory.GetFiles(t.Path, "*.partial", SearchOption.AllDirectories).Length}");
        Assert.Equal(0, left);
        Assert.Empty(Directory.GetFiles(t.Path, "*.partial", SearchOption.AllDirectories));
    }
}
