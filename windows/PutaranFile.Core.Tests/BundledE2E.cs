using System.Text.Json;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>Runs only when <c>PUTARANFILE_E2E_BUNDLED</c> points at the <c>bundled</c> folder of an extracted release zip (CI does it for both zips).</summary>
public sealed class BundledE2EFactAttribute : FactAttribute
{
    public BundledE2EFactAttribute() { if (Environment.GetEnvironmentVariable("PUTARANFILE_E2E_BUNDLED") is not { Length: > 0 }) Skip = @"set PUTARANFILE_E2E_BUNDLED=<extracted zip>\bundled"; }
}

/// <summary>A PC with nothing installed: PATH is System32 only (no Python, no ffmpeg, no winget), the user profile and app data are empty folders. Everything must come from the zip.</summary>
[Collection("Processes")]
public class WindowsBundledE2E
{
    readonly Xunit.Abstractions.ITestOutputHelper _out;
    public WindowsBundledE2E(Xunit.Abstractions.ITestOutputHelper o) => _out = o;

    void Say(string line)
    {
        _out.WriteLine(line); Console.Error.WriteLine(line);
        if (Environment.GetEnvironmentVariable("PUTARANFILE_E2E_REPORT") is { Length: > 0 } f) File.AppendAllText(f, line + Environment.NewLine);
    }

    static async Task<ProcessOutcome> Run(Env env, string exe, IEnumerable<string> args, Runtime.EnginePython? eng = null)
    {
        var e = Runtime.Environment_(env);
        e["PYTHONPATH"] = string.Join(Path.PathSeparator, new[] { Runtime.ScriptsDir(env) }.Concat(eng?.Site ?? Array.Empty<string>()).Where(Directory.Exists));
        return await new ProcessRunner(exe, args, e, captureStdout: true).RunAsync(_ => { });
    }

    static async Task<JobCenter.Result> Job(Env env, string file, JobAction action, VideoPreset preset, TimeSpan timeout)
    {
        var jobs = new JobCenter(new RecentStore(null), (j, p) => Sidecar.Runner(j, p, env), 2, a => a());
        jobs.Submit(new[] { file }, action, preset, new AppSettings { Video = preset });
        await jobs.WhenIdle(timeout);
        var r = jobs.Recent[0];
        return new JobCenter.Result(r.Ok, r.Detail, r.Outputs);
    }

    [BundledE2EFact]
    public async Task TheZipWorksOnAPcWithNothingInstalled()
    {
        var bundled = Path.GetFullPath(Environment.GetEnvironmentVariable("PUTARANFILE_E2E_BUNDLED")!);
        using var t = new TempDir();
        var system32 = Environment.GetFolderPath(Environment.SpecialFolder.System);
        var env = t.Env.With("PUTARANFILE_BUNDLED", bundled).With("PATH", system32 + Path.PathSeparator + Path.GetDirectoryName(system32))
            .With("LOCALAPPDATA", t.Sub("local")).With("USERPROFILE", t.Sub("profile")).With("ProgramFiles", t.Sub("programfiles"));
        var full = JsonDocument.Parse(File.ReadAllText(Path.Combine(bundled, "manifest.json"))).RootElement.GetProperty("variant").GetString() == "full";
        var profile = full ? StorageProfile.Full : StorageProfile.Photo;
        Say($"variant: {(full ? "full" : "standard")}; PATH = {system32}; bundled = {bundled}");

        // 1. the app sees everything as bundled and has nothing to download
        var st = Setup.Status(profile, env);
        Assert.True(st.Ready, string.Join("; ", st.Items.Select(i => $"{i.Part}:{i.Ok}:{i.Detail}")));
        Assert.All(st.Items, i => Assert.True(i.Bundled, $"{i.Part}: {i.Detail}"));
        Assert.Equal(0, Setup.DownloadBytes(profile, env));
        Assert.StartsWith(bundled, Runtime.Ffmpeg(env)!, StringComparison.OrdinalIgnoreCase);
        Assert.StartsWith(bundled, Runtime.FileeCli(env), StringComparison.OrdinalIgnoreCase);
        Say("status: every part is Siap Pakai (Bundled), 0 bytes to download");

        // 2. smart-rembg doctor with the bundled Python alone
        var eng = Runtime.Engine(Setup.EngineMarkers(profile), env)!;
        Assert.True(eng.Bundled);
        var doc = await Run(env, eng.Python, new[] { "-P", "-B", "-m", "smart_rembg", "doctor", "--profile", profile.Wire() }, eng);
        var d = doc.Stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => JobEvent.Decode(l.Trim())).First(e => e?.Kind == EventKind.Doctor)!;
        Say("doctor: " + (d.Ok ? "ok" : string.Join(", ", d.Missing ?? Array.Empty<string>())));
        Assert.True(d.Ok, string.Join(", ", d.Missing ?? Array.Empty<string>()));

        var enc = await Run(env, Runtime.Ffmpeg(env)!, new[] { "-hide_banner", "-encoders" });
        foreach (var want in new[] { "libx264", "prores_ks", "libvpx-vp9", "libopus" }) Assert.Contains(want, enc.Stdout);
        Say("ffmpeg encoders: " + string.Join(" ", new[] { "libx264", "prores_ks", "libvpx-vp9", "libopus", "h264_nvenc", "h264_amf", "h264_qsv" }.Where(enc.Stdout.Contains)));

        // 3. a real photo through the app's own runner (a red disc on white), offline
        var src = Path.Combine(t.Path, "disc.png");
        var make = await Run(env, eng.Python, new[] { "-I", "-B", "-c", $"from PIL import Image, ImageDraw; im=Image.new('RGB',(320,320),'white'); ImageDraw.Draw(im).ellipse((60,60,260,260),fill=(200,20,20)); im.save(r'{src}')" }, eng);
        Assert.Equal(0, make.ExitCode);
        var photo = await Job(env, src, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, TimeSpan.FromMinutes(10));
        Assert.True(photo.Ok, photo.Detail);
        var png = File.ReadAllBytes(photo.Outputs[0]);
        Assert.Equal(6, png[25]);  // PNG colour type 6 = RGBA
        Say($"photo job ok: {Path.GetFileName(photo.Outputs[0])} ({png.Length} bytes, RGBA)");

        // 4. filee converts, ffmpeg compresses
        var conv = await Job(env, src, JobAction.Convert("jpg"), VideoPreset.WebmAlpha, TimeSpan.FromMinutes(5));
        Assert.True(conv.Ok, conv.Detail); Assert.True(File.Exists(conv.Outputs[0]));
        Say($"filee conversion ok: {Path.GetFileName(conv.Outputs[0])}");
        var clip = Path.Combine(t.Path, "clip.mp4");
        var mk = await Run(env, Runtime.Ffmpeg(env)!, new[] { "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=white:s=160x160:r=10:d=1", "-vf", "drawbox=x=40:y=40:w=80:h=80:color=red:t=fill", "-pix_fmt", "yuv420p", clip });
        Assert.Equal(0, mk.ExitCode);
        var comp = await Job(env, clip, JobAction.Compress, VideoPreset.WebmAlpha, TimeSpan.FromMinutes(5));
        Assert.True(comp.Ok, comp.Detail); Assert.True(File.Exists(comp.Outputs[0]));
        Say($"ffmpeg compression ok: {Path.GetFileName(comp.Outputs[0])}");

        // 5. the Full zip: a real video job (CPU PyTorch) and a cancelled one leave no python/ffmpeg behind
        if (full)
        {
            var video = await Job(env, clip, JobAction.RemoveBg(Media.Video), VideoPreset.WebmAlpha, TimeSpan.FromMinutes(25));
            Assert.True(video.Ok, video.Detail);
            Assert.EndsWith("_webm_alpha.webm", video.Outputs[0]);
            var probe = await Run(env, Path.Combine(Path.GetDirectoryName(Runtime.Ffmpeg(env)!)!, Runtime.Exe("ffprobe")), new[] { "-v", "error", "-show_streams", "-of", "default=nw=1", video.Outputs[0] });
            Assert.Contains("codec_name=vp9", probe.Stdout); Assert.Contains("alpha_mode=1", probe.Stdout);
            Say("video job ok: WebM vp9 with alpha_mode=1");

            var jobs = new JobCenter(new RecentStore(null), (j, p) => Sidecar.Runner(j, p, env), 2, a => a());
            jobs.Submit(new[] { clip }, JobAction.RemoveBg(Media.Video), VideoPreset.Mp4Green, new AppSettings { Video = VideoPreset.Mp4Green });
            for (var i = 0; i < 600 && !jobs.Jobs.Any(j => j.Pct >= 10); i++) await Task.Delay(100);
            Assert.Contains(jobs.Jobs, j => j.Pct >= 10);
            jobs.CancelAll();
            await jobs.WhenIdle(TimeSpan.FromSeconds(30));
            await Task.Delay(1500);
            var left = System.Diagnostics.Process.GetProcessesByName("python").Count(p => { try { return p.MainModule?.FileName?.StartsWith(bundled, StringComparison.OrdinalIgnoreCase) == true; } catch { return false; } })
                       + System.Diagnostics.Process.GetProcessesByName("ffmpeg").Length;
            Say($"after cancel: {left} python/ffmpeg process(es) left, partial files: {Directory.GetFiles(t.Path, "*.partial", SearchOption.AllDirectories).Length}");
            Assert.Equal(0, left);
            Assert.Empty(Directory.GetFiles(t.Path, "*.partial", SearchOption.AllDirectories));
        }

        // 6. nothing was written into the package
        var pycache = Directory.GetDirectories(bundled, "__pycache__", SearchOption.AllDirectories).Select(d => Path.GetRelativePath(bundled, d)).ToArray();
        Assert.True(pycache.Length == 0, "__pycache__ written into the package: " + string.Join(" | ", pycache));
        Say("package untouched: no __pycache__ inside bundled");
    }
}
