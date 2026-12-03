using System.Diagnostics;

namespace PutaranFile.Core;

/// <summary>Environment overrides for tests; null = the real process environment.</summary>
public sealed class Env
{
    readonly IReadOnlyDictionary<string, string?>? _o;
    public Env(IReadOnlyDictionary<string, string?>? overrides = null) => _o = overrides;
    public static Env Real { get; } = new();
    public Env With(string key, string? value) => new(new Dictionary<string, string?>(_o ?? new Dictionary<string, string?>()) { [key] = value });
    public string? this[string key] => _o is not null && _o.TryGetValue(key, out var v) ? v : Environment.GetEnvironmentVariable(key);
}

/// <summary>Where the runtime pieces live on THIS PC: <c>%LOCALAPPDATA%\PutaranFile</c> (<c>PUTARANFILE_HOME</c> replaces it). Same shape as the macOS runtime home:
/// <c>filee\</c>, <c>smart-rembg\</c> (scripts, <c>.venv</c>, <c>models</c>, <c>vendor</c>), <c>bin\</c> (optional ffmpeg/python links), <c>settings.json</c>, <c>recent.json</c>.</summary>
public static class Runtime
{
    public static string Home(Env? env = null)
    {
        env ??= Env.Real;
        return env["PUTARANFILE_HOME"] is { Length: > 0 } h ? h : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PutaranFile");
    }
    public static string Rembg(Env? env = null) => Path.Combine(Home(env), "smart-rembg");
    public static string Exe(string name) => OperatingSystem.IsWindows() ? name + ".exe" : name;
    public static string VenvPython(Env? env = null) => Path.Combine(Rembg(env), ".venv", OperatingSystem.IsWindows() ? "Scripts" : "bin", Exe("python"));
    public static string SitePackages(Env? env = null)
    {
        var venv = Path.Combine(Rembg(env), ".venv");
        if (OperatingSystem.IsWindows()) return Path.Combine(venv, "Lib", "site-packages");
        var lib = Path.Combine(venv, "lib");
        var py = Directory.Exists(lib) ? Directory.GetDirectories(lib, "python3*").FirstOrDefault() : null;
        return Path.Combine(py ?? Path.Combine(lib, "python3.12"), "site-packages");
    }
    public static string FileeCli(Env? env = null) => Path.Combine(Home(env), "filee", Exe("filee-cli"));
    public static string Settings(Env? env = null) => Path.Combine(Home(env), "settings.json");
    public static string RecentFile(Env? env = null) => Path.Combine(Home(env), "recent.json");

    static IEnumerable<string> PathDirs(Env env) => (env["PATH"] ?? "").Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries);

    static IEnumerable<string> ExtraBinDirs(Env env)
    {
        yield return Path.Combine(Home(env), "bin");
        if (!OperatingSystem.IsWindows()) yield break;
        var local = env["LOCALAPPDATA"] ?? "";
        yield return Path.Combine(local, "Microsoft", "WinGet", "Links");  // where `winget install Gyan.FFmpeg` puts its shim
        yield return Path.Combine(env["USERPROFILE"] ?? "", "scoop", "shims");
        yield return @"C:\ProgramData\chocolatey\bin";
        yield return @"C:\ffmpeg\bin";
    }

    /// <summary>The environment every external tool gets: our <c>bin</c> and the usual install spots on PATH (an app started from Explorer may have an old PATH), UTF-8 for Python.</summary>
    public static Dictionary<string, string> Environment_(Env? env = null)
    {
        env ??= Env.Real;
        var path = string.Join(Path.PathSeparator, ExtraBinDirs(env).Where(Directory.Exists).Concat(PathDirs(env)));
        return new() { ["PATH"] = path, ["PYTHONUTF8"] = "1", ["PYTHONIOENCODING"] = "utf-8" };
    }

    /// <summary><c>PUTARANFILE_&lt;NAME&gt;</c> (a full path) wins; then our bin, the usual install spots and PATH.</summary>
    public static string? Find(string name, string overrideVar, Env? env = null)
    {
        env ??= Env.Real;
        if (env[overrideVar] is { Length: > 0 } o && File.Exists(o)) return o;
        return ExtraBinDirs(env).Concat(PathDirs(env)).Select(d => Path.Combine(d, Exe(name))).FirstOrDefault(File.Exists);
    }

    public static string? Ffmpeg(Env? env = null) => Find("ffmpeg", "PUTARANFILE_FFMPEG", env);

    /// <summary>Python 3.12: override, the python.org / winget install spots, then PATH. The Microsoft Store stub in WindowsApps is skipped (it opens the Store).</summary>
    public static string? Python(Env? env = null)
    {
        env ??= Env.Real;
        var local = env["LOCALAPPDATA"] ?? "";
        var candidates = new List<string>();
        if (env["PUTARANFILE_PYTHON"] is { Length: > 0 } o) candidates.Add(o);
        if (OperatingSystem.IsWindows())
        {
            candidates.Add(Path.Combine(local, "Programs", "Python", "Python312", "python.exe"));
            candidates.Add(Path.Combine(env["ProgramFiles"] ?? @"C:\Program Files", "Python312", "python.exe"));
        }
        candidates.AddRange(ExtraBinDirs(env).Concat(PathDirs(env)).SelectMany(d => new[] { Path.Combine(d, Exe("python3.12")), Path.Combine(d, Exe("python")) }));
        return candidates.Where(c => File.Exists(c) && !c.Contains("WindowsApps", StringComparison.OrdinalIgnoreCase)).FirstOrDefault(IsPython312);
    }

    static bool IsPython312(string exe)
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo(exe, "--version") { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false, CreateNoWindow = true });
            if (p is null || !p.WaitForExit(5000)) { try { p?.Kill(); } catch { } return false; }
            return (p.StandardOutput.ReadToEnd() + p.StandardError.ReadToEnd()).Contains("3.12.");
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { return false; }
    }

    /// <summary>What to paste in a terminal for the tools only the user installs (never run by the app).</summary>
    public static string InstallCommand(IEnumerable<string> missing) =>
        string.Join(" ; ", missing.Select(m => m switch { "ffmpeg" => "winget install -e --id Gyan.FFmpeg", "python" => "winget install -e --id Python.Python.3.12", _ => $"winget install {m}" }));

    /// <summary>Free space where <paramref name="path"/> will be written (nearest existing parent), or null when the OS will not say.</summary>
    public static long? FreeBytes(string path)
    {
        try
        {
            var d = Path.GetFullPath(path);
            while (!Directory.Exists(d) && Path.GetDirectoryName(d) is { } up) d = up;
            return new DriveInfo(Path.GetPathRoot(d) ?? d).AvailableFreeSpace;
        }
        catch (Exception e) when (e is ArgumentException or IOException or UnauthorizedAccessException) { return null; }
    }
}
