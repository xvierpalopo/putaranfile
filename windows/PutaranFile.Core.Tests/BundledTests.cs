using System.Security.Cryptography;
using System.Text.Json;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>The app package's runtime (<c>bundled\</c> next to the exe), without the real 2 GB: sparse model files of the exact sizes, empty stand-ins for the programs.
/// The manifest carries real sizes and hashes for the small files, so duplicate detection can be tested with 4 KB "models".</summary>
static class FakeBundle
{
    static string Hex(byte[] b) => Convert.ToHexString(SHA256.HashData(b)).ToLowerInvariant();

    public static string Make(TempDir t, bool torch, IDictionary<string, byte[]>? manifest = null)
    {
        var b = t.Sub("app", "bundled");
        foreach (var rel in new[] { Path.Combine("bin", Runtime.Exe("ffmpeg")), Path.Combine("bin", Runtime.Exe("ffprobe")), Path.Combine("filee", Runtime.Exe("filee-cli")), Path.Combine("python", Runtime.Exe("python")) })
            Fake.Touch(Path.Combine(b, rel));
        var site = Path.Combine(b, "python", "Lib", "site-packages");
        var profile = torch ? StorageProfile.Full : StorageProfile.Photo;
        foreach (var m in Setup.EngineMarkers(profile)) Directory.CreateDirectory(Path.Combine(site, m));
        foreach (var f in Setup.Models(profile))
        {
            var u = Path.Combine(b, "smart-rembg", "models", f.Path.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(Path.GetDirectoryName(u)!);
            using var fs = File.Create(u); fs.SetLength(f.Bytes);
        }
        if (torch) Directory.CreateDirectory(Path.Combine(b, "smart-rembg", "vendor", "MatAnyone", "matanyone"));
        var files = new Dictionary<string, object>();
        foreach (var (rel, data) in manifest ?? new Dictionary<string, byte[]>())
        {
            var u = Path.Combine(b, rel.Replace('/', Path.DirectorySeparatorChar));
            if (!File.Exists(u)) { Directory.CreateDirectory(Path.GetDirectoryName(u)!); File.WriteAllBytes(u, data); }  // a stand-in of the real size stays for the readiness checks
            files[rel] = new { bytes = data.Length, sha256 = Hex(data) };
        }
        File.WriteAllText(Path.Combine(b, "manifest.json"), JsonSerializer.Serialize(new { variant = "test", files, trees = new { filee = Storage.TreeDigest(Path.Combine(b, "filee")) } }));
        return b;
    }

    public static Env With(TempDir t, string bundled) => t.Env.With("PUTARANFILE_BUNDLED", bundled);
}

public class LayeredRuntimeTests
{
    [Fact]
    public void BundledToolsComeBeforeAppDataAndAppDataBeforeTheSystem()
    {
        using var t = new TempDir();
        var home = Runtime.Home(t.Env);
        Fake.Touch(Path.Combine(home, "bin", Runtime.Exe("ffmpeg"))); Fake.Touch(Runtime.FileeCli(t.Env));
        Assert.Equal(Path.Combine(home, "bin", Runtime.Exe("ffmpeg")), Runtime.Ffmpeg(t.Env));  // no bundled folder yet: app data answers
        var b = FakeBundle.Make(t, torch: false); var env = FakeBundle.With(t, b);
        Assert.Equal(Path.Combine(b, "bin", Runtime.Exe("ffmpeg")), Runtime.Ffmpeg(env));
        Assert.Equal(Path.Combine(b, "filee", Runtime.Exe("filee-cli")), Runtime.FileeCli(env));
        Assert.Equal(Runtime.BundledPython(env), Runtime.Python(env));
        var e = Runtime.Environment_(env);
        Assert.StartsWith(Path.Combine(b, "bin") + Path.PathSeparator + Path.Combine(home, "bin"), e["PATH"]);
        Assert.Equal(b, e["PUTARANFILE_BUNDLED"]); Assert.Equal(home, e["PUTARANFILE_HOME"]); Assert.Equal(Path.Combine(home, ".pycache"), e["PYTHONPYCACHEPREFIX"]);
    }

    [Fact]
    public void EachJobGetsTheInterpreterThatHasWhatItNeeds()
    {
        using var t = new TempDir();
        var b = FakeBundle.Make(t, torch: false); var env = FakeBundle.With(t, b);  // Standard: the photo engine only
        var photo = Runtime.Engine(Setup.EngineMarkers(StorageProfile.Photo), env)!;
        Assert.True(photo.Bundled); Assert.Equal(Runtime.BundledPython(env), photo.Python);
        Assert.Null(Runtime.Engine(Setup.EngineMarkers(StorageProfile.Full), env));

        // a v0.2.0 venv with PyTorch (upgrade): video uses it, photo still uses the package's Python
        Fake.Home(t, video: true);
        Assert.True(Runtime.Engine(Setup.EngineMarkers(StorageProfile.Photo), env)!.Bundled);
        var video = Runtime.Engine(Setup.EngineMarkers(StorageProfile.Full), env)!;
        Assert.False(video.Bundled); Assert.Equal(Runtime.VenvPython(env), video.Python);
        Directory.Delete(Path.Combine(Runtime.Rembg(env), ".venv"), true);

        // the Video module installed beside the package: the package's Python plus its site folder
        Directory.CreateDirectory(Path.Combine(Runtime.VideoSite(env), "torch"));
        var withModule = Runtime.Engine(Setup.EngineMarkers(StorageProfile.Full), env)!;
        Assert.True(withModule.Bundled); Assert.Equal(new[] { Runtime.VideoSite(env) }, withModule.Site);
    }

    [Fact]
    public void StandardBundleIsReadyForPhotoAtOnceAndOnlyTheVideoModuleIsMissing()
    {
        using var t = new TempDir();
        var env = FakeBundle.With(t, FakeBundle.Make(t, torch: false));
        foreach (var p in new[] { StorageProfile.Core, StorageProfile.Photo })
        {
            var st = Setup.Status(p, env);
            Assert.True(st.Ready && !st.CanPrepare && st.Items.All(i => i.Bundled), p.ToString());  // nothing to download, every row says Bundled
            Assert.Equal(0, Setup.DownloadBytes(p, env));
        }
        var full = Setup.Status(StorageProfile.Full, env);
        Assert.False(full.Ready);
        Assert.False(full.IsOk(EnginePart.Engine) || full.IsOk(EnginePart.Models));
        Assert.True(full.IsOk(EnginePart.Filee) && full.IsOk(EnginePart.Python) && full.CanPrepare);
        Assert.Contains("Modul Video", full.Items.First(i => i.Part == EnginePart.Engine).Detail);
        Assert.Equal(StorageProfile.Photo, Setup.InstalledProfile(env));
    }

    [Fact]
    public void FullBundleIsReadyForEverythingWithZeroDownloads()
    {
        using var t = new TempDir();
        var env = FakeBundle.With(t, FakeBundle.Make(t, torch: true));
        var st = Setup.Status(StorageProfile.Full, env);
        Assert.True(st.Ready && !st.CanPrepare && st.Items.All(i => i.Bundled && i.Detail == "Siap Pakai (Bundled)"));
        Assert.Equal(StorageProfile.Full, Setup.InstalledProfile(env));
        Assert.Equal(0, Setup.DownloadBytes(StorageProfile.Full, env));
        Assert.False(Directory.Exists(Runtime.Home(env)));  // reading the status wrote nothing
    }

    [Fact]
    public void AModelInAppDataIsNotDownloadedAgainAndAShortOneIsNotAModel()
    {
        using var t = new TempDir(); Fake.Home(t);
        var models = Path.Combine(Runtime.Rembg(t.Env), "models");
        Assert.Equal(models, Setup.ModelDir("BiRefNet-general.onnx", t.Env));
        using (var fs = new FileStream(Path.Combine(models, "matanyone", "config.json"), FileMode.Open)) fs.SetLength(3);
        Assert.Null(Setup.ModelDir("matanyone/model.safetensors", t.Env));  // weights without their config are not usable
    }
}

public class DuplicateTests
{
    static readonly byte[] Model = Enumerable.Repeat((byte)7, 4096).ToArray();

    /// <summary>v0.2.0 installed in app data, then the user runs a bundled v0.3.0: same model, same filee, a venv the package now covers.</summary>
    static Env Upgraded(TempDir t, bool bundledTorch = false, bool venvTorch = false, bool sameModel = true)
    {
        var b = FakeBundle.Make(t, bundledTorch, new Dictionary<string, byte[]> { ["smart-rembg/models/BiRefNet-general.onnx"] = Model });
        var env = FakeBundle.With(t, b); var home = Runtime.Home(env);
        Directory.CreateDirectory(Path.Combine(home, "smart-rembg", "models")); Directory.CreateDirectory(Path.Combine(home, "filee"));
        File.WriteAllBytes(Path.Combine(home, "smart-rembg", "models", "BiRefNet-general.onnx"), sameModel ? Model : Enumerable.Repeat((byte)1, 4096).ToArray());
        File.Copy(Path.Combine(b, "filee", Runtime.Exe("filee-cli")), Path.Combine(home, "filee", Runtime.Exe("filee-cli")));  // the same release v0.2.0 downloaded...
        File.WriteAllText(Path.Combine(home, "filee", "filee.portable"), "x"); Directory.CreateDirectory(Path.Combine(home, "filee", "data")); File.WriteAllText(Path.Combine(home, "filee", "data", "filee.log"), "log");  // ...in portable mode: the marker and what filee wrote since
        Fake.Touch(Runtime.VenvPython(env));
        foreach (var m in Setup.EngineMarkers(venvTorch ? StorageProfile.Full : StorageProfile.Photo)) Directory.CreateDirectory(Path.Combine(Runtime.SitePackages(env), m));
        File.WriteAllText(Path.Combine(home, "recent.json"), "[]"); File.WriteAllText(Path.Combine(home, "settings.json"), "{\"hasCompletedOnboarding\":true}");
        return env;
    }

    [Fact]
    public void IdenticalCopiesAreFoundAndRemovingThemKeepsEverythingWorkingAndAllUserData()
    {
        using var t = new TempDir(); var env = Upgraded(t);
        var found = Storage.Duplicates(env);
        Assert.Equal(new[] { "Konverter filee", "Mesin Python v0.2.0 (venv)", "Model BiRefNet" }, found.Select(d => d.Title).Order().ToArray());
        Assert.All(found, d => Assert.True(d.Bytes > 0));
        Storage.RemoveDuplicates(found, env);
        var home = Runtime.Home(env);
        Assert.All(found, d => Assert.False(File.Exists(d.Path) || Directory.Exists(d.Path)));
        Assert.True(File.Exists(Path.Combine(home, "recent.json")) && File.Exists(Path.Combine(home, "settings.json")));  // preferences and history survive
        Assert.True(Setup.Status(StorageProfile.Photo, env).Ready);  // the bundled copies carry on
        Assert.Empty(Storage.Duplicates(env));
    }

    [Fact]
    public void ADifferentFileWithTheSameNameIsNotADuplicate()
    {
        using var t = new TempDir(); var env = Upgraded(t, sameModel: false);
        Assert.DoesNotContain(Storage.Duplicates(env), d => d.Title == "Model BiRefNet");
    }

    [Fact]
    public void AVenvWithPyTorchSurvivesWhileThePackageHasNoVideoModule()
    {
        using var keep = new TempDir(); var env = Upgraded(keep, bundledTorch: false, venvTorch: true);
        Assert.DoesNotContain(Storage.Duplicates(env), d => d.Title.StartsWith("Mesin Python"));
        Assert.False(Runtime.Engine(Setup.EngineMarkers(StorageProfile.Full), env)!.Bundled);  // and it is what video would run on
        using var covered = new TempDir(); var env2 = Upgraded(covered, bundledTorch: true, venvTorch: true);
        Assert.Contains(Storage.Duplicates(env2), d => d.Title.StartsWith("Mesin Python"));
    }

    [Fact]
    public void ADifferentFileeReleaseIsNotADuplicate()
    {
        using var t = new TempDir(); var env = Upgraded(t);
        File.WriteAllText(Path.Combine(Runtime.Home(env), "filee", "Filee.dll"), "another release");  // one more file than the package's
        Assert.DoesNotContain(Storage.Duplicates(env), d => d.Title == "Konverter filee");
    }

    [Fact]
    public void WithoutABundledRuntimeThereIsNothingToDeduplicate()
    {
        using var t = new TempDir(); Fake.Home(t);
        Assert.Empty(Storage.Duplicates(t.Env));
    }
}

public class VideoModuleTests
{
    /// <summary>A "Python" that installs by creating <c>&lt;--target&gt;\torch</c>: the runner's contract (build in video-site.part, rename on success) without PyPI.</summary>
    static string FakePython(TempDir t, string name, bool fail)
    {
        var body = fail
            ? "@echo off\r\necho ERROR: no matching distribution 1>&2\r\nexit /b 1\r\n"
            : "@echo off\r\nset T=\r\n:loop\r\nif \"%~1\"==\"\" goto done\r\nif \"%~1\"==\"--target\" set T=%~2\r\nshift\r\ngoto loop\r\n:done\r\nif defined T mkdir \"%T%\\torch\" 2>nul\r\nexit /b 0\r\n";
        var p = t.Sub("py", name + ".cmd"); Directory.CreateDirectory(Path.GetDirectoryName(p)!); File.WriteAllText(p, body);
        return p;
    }

    [WindowsFact]
    public async Task TheVideoModuleAppearsOnlyAfterPipFinished()
    {
        using var t = new TempDir();
        var b = FakeBundle.Make(t, torch: false); var env = FakeBundle.With(t, b);
        File.WriteAllText(Path.Combine(b, "smart-rembg", "requirements.video.lock.txt"), "torch-dep==1\nother==2\n");
        Directory.CreateDirectory(Runtime.Home(env));
        var runner = new SetupRunner(env, hardware: _ => new HardwareInfo("cpu", "test", Array.Empty<Gpu>()));

        await Assert.ThrowsAsync<SetupException>(() => runner.InstallVideoModuleAsync(FakePython(t, "fail", true), null, _ => { }, default));
        Assert.False(Directory.Exists(Runtime.VideoSite(env)));  // a failed install is not a module

        await runner.InstallVideoModuleAsync(FakePython(t, "ok", false), null, _ => { }, default);
        Assert.True(Directory.Exists(Path.Combine(Runtime.VideoSite(env), "torch")));
        Assert.False(Directory.Exists(Runtime.VideoSite(env) + ".part"));
        Storage.RemoveVideo(env);
        Assert.False(Directory.Exists(Runtime.VideoSite(env)));
    }

    [Fact]
    public async Task TheCudaUpgradeIsOnlyOfferedToNvidiaWithAPackageThatCarriesPython()
    {
        using var t = new TempDir();
        var env = FakeBundle.With(t, FakeBundle.Make(t, torch: true));
        Assert.False(SetupRunner.VideoIsCuda(env));
        Fake.Touch(Path.Combine(Runtime.VideoSite(env), "torch", "lib", "torch_cuda.dll"));
        Assert.True(SetupRunner.VideoIsCuda(env));
        var cpuBox = new SetupRunner(env, hardware: _ => new HardwareInfo("amd", "test", Array.Empty<Gpu>()));
        await Assert.ThrowsAsync<SetupException>(() => cpuBox.UpgradeVideoToCudaAsync((_, _) => { }));
    }
}

public class PackagingSyncTests
{
    /// <summary>The packaging scripts (macOS and Windows) fetch MatAnyone from <c>scripts/matanyone-files.txt</c>; the app's Setup from <c>Setup.MatAnyoneFiles</c>. One list.</summary>
    [Fact]
    public void TheScriptsAndTheAppFetchTheSameMatAnyoneFiles()
    {
        var txt = HardwareTests.FindRepoFile("scripts/matanyone-files.txt");
        Assert.Equal(Setup.MatAnyoneFiles, File.ReadAllLines(txt).Where(l => l.Length > 0).ToArray());
    }
}
