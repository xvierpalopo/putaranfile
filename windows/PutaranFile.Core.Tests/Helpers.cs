using Xunit;
using PutaranFile.Core;

namespace PutaranFile.Core.Tests;

/// <summary>A [Fact] that only runs on Windows (Job Object tests): elsewhere it is reported as skipped.</summary>
public sealed class WindowsFactAttribute : FactAttribute
{
    public WindowsFactAttribute() { if (!OperatingSystem.IsWindows()) Skip = "needs Windows (Win32 Job Object)"; }
}

/// <summary>Opt-in end-to-end tests that download real things: set PUTARANFILE_E2E=1.</summary>
public sealed class E2EFactAttribute : FactAttribute
{
    public E2EFactAttribute() { if (Environment.GetEnvironmentVariable("PUTARANFILE_E2E") != "1") Skip = "set PUTARANFILE_E2E=1"; }
}

public sealed class TempDir : IDisposable
{
    public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "pf-" + Guid.NewGuid().ToString("N")[..10]);
    public TempDir() => Directory.CreateDirectory(Path);
    public string Sub(params string[] parts) => System.IO.Path.Combine(new[] { Path }.Concat(parts).ToArray());
    public string File(string rel, string text = "x") { var p = Sub(rel); Directory.CreateDirectory(System.IO.Path.GetDirectoryName(p)!); System.IO.File.WriteAllText(p, text); return p; }
    public Env Env => new(new Dictionary<string, string?> { ["PUTARANFILE_HOME"] = Sub("home") });
    public void Dispose() { try { Directory.Delete(Path, true); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
}

static class Fake
{
    /// <summary>A complete runtime home without the real 2 GB: sparse model files of the exact sizes, a fake venv python and fake filee.</summary>
    public static void Home(TempDir t, bool video = true)
    {
        var env = t.Env;
        Touch(Runtime.FileeCli(env)); Touch(Runtime.VenvPython(env));
        foreach (var m in Setup.EngineMarkers(video ? StorageProfile.Full : StorageProfile.Photo)) Directory.CreateDirectory(Path.Combine(Runtime.SitePackages(env), m));
        var models = Setup.Models(video ? StorageProfile.Full : StorageProfile.Photo);
        foreach (var f in models)
        {
            var u = Path.Combine(Runtime.Rembg(env), "models", f.Path);
            Directory.CreateDirectory(Path.GetDirectoryName(u)!);
            using var fs = File.Create(u); fs.SetLength(f.Bytes);
        }
        if (video) Directory.CreateDirectory(Path.Combine(Runtime.Rembg(env), "vendor", "MatAnyone", "matanyone"));
    }

    public static void Touch(string path, int bytes = 1) { Directory.CreateDirectory(Path.GetDirectoryName(path)!); File.WriteAllBytes(path, new byte[bytes]); }
}
