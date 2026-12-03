using System.Diagnostics;
using System.IO.Compression;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;

namespace PutaranFile.Core;

/// <summary>First-Run Setup: what a PC needs before the app can do everything, and the one-button installer for the parts the app may download
/// (filee, the Python engine, the AI models). ffmpeg and Python 3.12 belong to the user: we show the winget command.</summary>
public enum EnginePart { Filee, Ffmpeg, Python, Engine, Models }

public sealed record EngineItem(EnginePart Part, bool Ok, string Title, string Detail, string? Fix);

public sealed class EngineStatus
{
    public IReadOnlyList<EngineItem> Items { get; }
    public EngineStatus(IReadOnlyList<EngineItem> items) => Items = items;
    public bool Ready => Items.All(i => i.Ok);
    public bool IsOk(EnginePart p) => Items.FirstOrDefault(i => i.Part == p)?.Ok ?? false;
    bool Has(EnginePart p) => Items.Any(i => i.Part == p);
    /// <summary>"Siapkan Engine" can do something: filee is missing, or the AI engine / models are and Python 3.12 is there to build the venv.</summary>
    public bool CanPrepare => !IsOk(EnginePart.Filee) || (Has(EnginePart.Engine) && (!IsOk(EnginePart.Engine) || !IsOk(EnginePart.Models)) && IsOk(EnginePart.Python));
}

public sealed class SetupException : Exception { public SetupException(string m) : base(m) { } }

public static class Setup
{
    /// <summary>Mirror of <c>FILES</c> in <c>smart_rembg/models.py</c> (exact sizes: that is how <c>smart-rembg setup</c> decides a model is complete).</summary>
    public static readonly (string Path, long Bytes)[] ModelFiles =
    {
        ("BiRefNet-general.onnx", 972_666_916), ("matanyone/model.safetensors", 141_199_924), ("matanyone/config.json", 2_898),
    };
    public static (string Path, long Bytes)[] Models(StorageProfile p) => p == StorageProfile.Core ? Array.Empty<(string, long)>() : p == StorageProfile.Photo ? ModelFiles.Take(1).ToArray() : ModelFiles;
    public static long ModelBytes(StorageProfile p) => Models(p).Sum(m => m.Bytes);

    /// <summary>MatAnyone (S-Lab License 1.0, non-commercial) is fetched file by file from the authors' repository at this commit (the repo is ~70 MB of demo media).
    /// Same list and commit as the macOS app.</summary>
    public const string MatAnyoneCommit = "e5ddc534c1fff9bb9e54cf476095d29071b7cb4f";
    public static readonly string[] MatAnyoneFiles =
    {
        "LICENSE", "matanyone/__init__.py", "matanyone/config/__init__.py", "matanyone/config/data/base.yaml",
        "matanyone/config/data/datasets.yaml", "matanyone/config/eval_matanyone_config.yaml",
        "matanyone/config/hydra/job_logging/custom-no-rank.yaml", "matanyone/config/hydra/job_logging/custom.yaml",
        "matanyone/config/model/base.yaml", "matanyone/config/train_config.yaml", "matanyone/dataset/__init__.py",
        "matanyone/dataset/augmentation.py", "matanyone/dataset/im_dataset.py", "matanyone/dataset/setup_training_data.py",
        "matanyone/dataset/static_dataset.py", "matanyone/dataset/tps.py", "matanyone/dataset/utils.py",
        "matanyone/dataset/vm_dataset.py", "matanyone/dataset/vos_dataset.py", "matanyone/inference/__init__.py",
        "matanyone/inference/image_feature_store.py", "matanyone/inference/inference_core.py",
        "matanyone/inference/kv_memory_store.py", "matanyone/inference/memory_manager.py", "matanyone/inference/object_info.py",
        "matanyone/inference/object_manager.py", "matanyone/inference/utils/__init__.py",
        "matanyone/inference/utils/args_utils.py", "matanyone/model/__init__.py", "matanyone/model/aux_modules.py",
        "matanyone/model/big_modules.py", "matanyone/model/channel_attn.py", "matanyone/model/group_modules.py",
        "matanyone/model/losses.py", "matanyone/model/matanyone.py", "matanyone/model/modules.py",
        "matanyone/model/train_wrapper.py", "matanyone/model/trainer.py", "matanyone/model/transformer/__init__.py",
        "matanyone/model/transformer/object_summarizer.py", "matanyone/model/transformer/object_transformer.py",
        "matanyone/model/transformer/positional_encoding.py", "matanyone/model/transformer/transformer_layers.py",
        "matanyone/model/utils/__init__.py", "matanyone/model/utils/memory_utils.py",
        "matanyone/model/utils/parameter_groups.py", "matanyone/model/utils/resnet.py", "matanyone/train.py",
        "matanyone/utils/__init__.py", "matanyone/utils/device.py", "matanyone/utils/get_default_model.py",
        "matanyone/utils/image_saver.py", "matanyone/utils/inference_utils.py", "matanyone/utils/log_integrator.py",
        "matanyone/utils/logger.py", "matanyone/utils/point_features.py", "matanyone/utils/tensor_utils.py",
        "matanyone/utils/time_estimator.py",
    };

    /// <summary>Folders whose presence says <c>pip install</c> got to the end (a cancelled install leaves a venv without them).</summary>
    public static string[] EngineMarkers(StorageProfile p) => p == StorageProfile.Full ? new[] { "onnxruntime", "pymatting", "cv2", "torch" } : new[] { "onnxruntime", "pymatting", "cv2" };

    public static bool EngineReady(StorageProfile p, Env? env = null) =>
        File.Exists(Runtime.VenvPython(env))
        && EngineMarkers(p).All(m => Directory.Exists(Path.Combine(Runtime.SitePackages(env), m)))
        && (p != StorageProfile.Full || Directory.Exists(Path.Combine(Runtime.Rembg(env), "vendor", "MatAnyone", "matanyone")));

    public static bool ModelsReady(StorageProfile p, Env? env = null) =>
        Models(p).All(m => { var f = Path.Combine(Runtime.Rembg(env), "models", m.Path); return File.Exists(f) && new FileInfo(f).Length == m.Bytes; });

    /// <summary>The biggest profile whose pieces are all on disk (null when not even filee is).</summary>
    public static StorageProfile? InstalledProfile(Env? env = null) =>
        new[] { StorageProfile.Full, StorageProfile.Photo, StorageProfile.Core }.Cast<StorageProfile?>().FirstOrDefault(p =>
        {
            var st = Status(p!.Value, env);
            return st.IsOk(EnginePart.Filee) && (p == StorageProfile.Core || (st.IsOk(EnginePart.Engine) && st.IsOk(EnginePart.Models)));
        });

    public static EngineStatus Status(StorageProfile profile, Env? env = null)
    {
        var ffmpeg = Runtime.Ffmpeg(env);
        var python = profile == StorageProfile.Core ? null : Runtime.Python(env);
        var missing = new List<string>();
        if (ffmpeg is null) missing.Add("ffmpeg");
        if (profile != StorageProfile.Core && python is null) missing.Add("python");
        var how = missing.Count == 0 ? null : Runtime.InstallCommand(missing);
        var full = profile == StorageProfile.Full;
        var items = new List<EngineItem>
        {
            new(EnginePart.Filee, File.Exists(Runtime.FileeCli(env)), "Konverter filee", File.Exists(Runtime.FileeCli(env)) ? "Terpasang" : "Belum ada · unduh ±180 MB, diperiksa SHA256", null),
            new(EnginePart.Ffmpeg, ffmpeg is not null, "ffmpeg", ffmpeg is null ? "Untuk video, audio, dan Kompres. Pasang lewat terminal:" : Path.GetDirectoryName(ffmpeg)!, ffmpeg is null ? how : null),
        };
        if (profile != StorageProfile.Core)
        {
            var eng = EngineReady(profile, env); var mod = ModelsReady(profile, env);
            items.Add(new(EnginePart.Python, python is not null, "Python 3.12", python is null ? "Untuk mesin AI Remove BG. Pasang lewat terminal:" : Path.GetDirectoryName(python)!, python is null ? how : null));
            items.Add(new(EnginePart.Engine, eng, "Mesin AI", eng ? "Terpasang" : full ? "Belum ada · unduh library Python (PyTorch ikut)" : "Belum ada · unduh ±0,3 GB library Python", null));
            items.Add(new(EnginePart.Models, mod, "Model AI", mod ? (full ? "BiRefNet dan MatAnyone" : "BiRefNet") : full ? "Belum ada · unduh ±1,1 GB (BiRefNet, MatAnyone)" : "Belum ada · unduh ±1,0 GB (BiRefNet)", null));
        }
        return new EngineStatus(items);
    }
}

public sealed record FileeSource(string Url, string Sha256, long Bytes)
{
    /// <summary>Filee 2.5.0 Windows x64 portable zip (self-contained .NET: coreclr.dll, filee-cli.exe at the root). SHA256 from the release's SHA256SUMS.txt.</summary>
    public static FileeSource Standard => new("https://github.com/KnifeLemon/Filee/releases/download/v2.5.0/Filee-2.5.0-win-Portable.zip",
        "a0e6c5f6b623f100c6ed6d4afae96f6efbee6c6e1ad790fe3e789fa4a9bfdf4f", 179_857_432);
}

/// <summary>Installs what <see cref="Setup.Status"/> reports missing under <see cref="Runtime.Home"/>. Idempotent: every step checks first, so a cancelled or failed run is simply run again
/// (downloads resume). Every external program runs through <see cref="ProcessRunner"/> (Job Object): Cancel kills the whole tree; what remains is only a <c>.part</c> that resumes,
/// never a half-finished file that looks complete (filee appears only after its SHA256 matched).</summary>
public sealed class SetupRunner
{
    static readonly HttpClient Http = new() { Timeout = Timeout.InfiniteTimeSpan };
    readonly Env _env; readonly FileeSource _filee; readonly string _matBase; readonly string? _scripts;
    readonly Func<DeviceMode, HardwareInfo> _hardware;

    string Home => Runtime.Home(_env);
    string Rembg => Runtime.Rembg(_env);
    string Downloads => Path.Combine(Home, ".downloads");

    /// <param name="scripts">Folder with <c>smart_rembg\</c> and the <c>requirements.*.lock.txt</c> files: <c>smart-rembg</c> next to the exe.</param>
    public SetupRunner(Env? env = null, FileeSource? filee = null, string? scripts = null, string? matAnyoneBase = null, Func<DeviceMode, HardwareInfo>? hardware = null)
    {
        _env = env ?? Env.Real; _filee = filee ?? FileeSource.Standard;
        _scripts = scripts ?? Path.Combine(AppContext.BaseDirectory, "smart-rembg");
        _matBase = matAnyoneBase ?? $"https://raw.githubusercontent.com/pq-yang/MatAnyone/{Setup.MatAnyoneCommit}";
        _hardware = hardware ?? Hardware.Detect;
    }

    // ---- scripts (small, copied next to the venv, models and vendor)

    /// <summary>Copies the bundled Python scripts into <c>home\smart-rembg</c>. Never writes through a link (a developer's linked checkout).</summary>
    public void SyncScripts()
    {
        if (!Directory.Exists(Path.Combine(_scripts!, "smart_rembg"))) throw new SetupException("Skrip mesin tidak ada di app ini. Unduh ulang paketnya.");
        if (new DirectoryInfo(Rembg).LinkTarget is not null) return;
        Directory.CreateDirectory(Rembg);
        var dst = Path.Combine(Rembg, "smart_rembg");
        if (Directory.Exists(dst)) Directory.Delete(dst, true);
        CopyDir(Path.Combine(_scripts!, "smart_rembg"), dst);
        foreach (var f in Directory.GetFiles(_scripts!, "requirements.*.lock.txt")) File.Copy(f, Path.Combine(Rembg, Path.GetFileName(f)), true);
    }

    static void CopyDir(string from, string to)
    {
        Directory.CreateDirectory(to);
        foreach (var f in Directory.GetFiles(from)) if (!f.EndsWith(".pyc")) File.Copy(f, Path.Combine(to, Path.GetFileName(f)), true);
        foreach (var d in Directory.GetDirectories(from)) if (Path.GetFileName(d) != "__pycache__") CopyDir(d, Path.Combine(to, Path.GetFileName(d)));
    }

    // ---- the run

    public async Task RunAsync(StorageProfile profile, Action<double, string> report, CancellationToken ct = default)
    {
        var st = Setup.Status(profile, _env); var python = profile != StorageProfile.Core;
        var hw = _hardware(DeviceMode.Auto);
        long need = 0;
        if (!st.IsOk(EnginePart.Filee)) need += 600_000_000;
        if (python && !st.IsOk(EnginePart.Engine)) need += profile == StorageProfile.Full ? (hw.Vendor == "nvidia" ? 6_000_000_000 : 2_000_000_000) : 700_000_000;
        if (python && !st.IsOk(EnginePart.Models)) need += profile == StorageProfile.Full ? 1_200_000_000 : 1_000_000_000;
        if (Runtime.FreeBytes(Home) is { } free && free < need + 500_000_000)
            throw new SetupException($"Ruang disk kurang: butuh ±{(need + 500_000_000) / 1e9:0.0} GB, tersedia {free / 1e9:0.0} GB.");
        Directory.CreateDirectory(Downloads);
        Action<double> Span(double a, double b, string label) => f => report(a + (b - a) * Math.Clamp(f, 0, 1), label);

        report(0, "Memeriksa");
        if (!st.IsOk(EnginePart.Filee)) await InstallFileeAsync(Span(0, 0.12, "Mengunduh filee"), ct);
        if (python && !st.IsOk(EnginePart.Engine))
        {
            var py = Runtime.Python(_env) ?? throw new SetupException("Python 3.12 belum ada. Pasang dulu (lihat perintah di atas).");
            report(0.12, "Menyiapkan skrip");
            SyncScripts();
            if (profile == StorageProfile.Full) { report(0.13, "Mengunduh MatAnyone"); await InstallMatAnyoneAsync(ct); }
            if (!File.Exists(Runtime.VenvPython(_env)))
            {
                report(0.14, "Membuat venv Python");
                Check(await ExecAsync(py, new[] { "-P", "-m", "venv", Path.Combine(Rembg, ".venv") }, ct: ct), "Membuat venv gagal");
            }
            await PipInstallAsync(profile, hw, Span(0.16, 0.60, "Memasang library Python"), ct);
        }
        if (python && !st.IsOk(EnginePart.Models))
        {
            if (!File.Exists(Runtime.VenvPython(_env))) throw new SetupException("Mesin AI belum siap, model belum bisa diunduh.");
            Check(await ExecAsync(Runtime.VenvPython(_env), new[] { "-P", "-m", "smart_rembg", "setup", "--profile", profile.Wire() }, py: true,
                watch: (Path.Combine(Rembg, "models"), Setup.ModelBytes(profile), Span(0.60, 0.97, "Mengunduh model AI")), ct: ct), "Mengunduh model gagal");
        }
        if (python && Runtime.Ffmpeg(_env) is not null && Setup.Status(profile, _env).IsOk(EnginePart.Engine))
        {
            report(0.97, "Memeriksa mesin AI");
            var o = await ExecAsync(Runtime.VenvPython(_env), new[] { "-P", "-m", "smart_rembg", "doctor", "--profile", profile.Wire() }, py: true, ct: ct);
            foreach (var line in o.Stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries))
                if (JobEvent.Decode(line.Trim()) is { Kind: EventKind.Doctor, Ok: false } d) throw new SetupException("Pemeriksaan gagal: " + string.Join(", ", d.Missing ?? Array.Empty<string>()));
        }
        try { Directory.Delete(Downloads, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        report(1, "Selesai");
    }

    // ---- steps

    /// <summary>Resumable download of <paramref name="url"/> into <paramref name="part"/> (HTTP Range); the file is complete when it has exactly <paramref name="bytes"/>.</summary>
    internal static async Task DownloadAsync(string url, string part, long bytes, Action<double> progress, CancellationToken ct)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(part)!);
        var have = File.Exists(part) ? new FileInfo(part).Length : 0;
        if (have > bytes) { File.Delete(part); have = 0; }
        if (have == bytes) return;
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        if (have > 0) req.Headers.Range = new RangeHeaderValue(have, null);
        using var resp = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        if (resp.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable) { File.Delete(part); throw new SetupException("Unduhan parsial tidak cocok, dibuang. Coba lagi."); }
        resp.EnsureSuccessStatusCode();
        if (have > 0 && resp.StatusCode != HttpStatusCode.PartialContent) have = 0;  // the server ignored Range: start over
        await using (var fs = new FileStream(part, have > 0 ? FileMode.Append : FileMode.Create, FileAccess.Write, FileShare.Read))
        await using (var body = await resp.Content.ReadAsStreamAsync(ct))
        {
            var buf = new byte[1 << 18]; int n;
            while ((n = await body.ReadAsync(buf, ct)) > 0) { await fs.WriteAsync(buf.AsMemory(0, n), ct); have += n; progress((double)have / bytes); }
        }
        if (new FileInfo(part).Length != bytes) throw new SetupException($"Unduhan tidak lengkap ({new FileInfo(part).Length} dari {bytes} byte). Jalankan lagi untuk melanjutkan.");
    }

    internal static async Task<string> Sha256Async(string file, CancellationToken ct)
    {
        await using var fs = File.OpenRead(file);
        return Convert.ToHexString(await SHA256.HashDataAsync(fs, ct)).ToLowerInvariant();
    }

    async Task InstallFileeAsync(Action<double> progress, CancellationToken ct)
    {
        var part = Path.Combine(Downloads, "filee.zip.part"); var stage = Path.Combine(Downloads, "filee-x");
        await DownloadAsync(_filee.Url, part, _filee.Bytes, progress, ct);
        if (await Sha256Async(part, ct) != _filee.Sha256) { File.Delete(part); throw new SetupException("filee: SHA256 tidak cocok. Unduhan dibuang, coba lagi."); }
        if (Directory.Exists(stage)) Directory.Delete(stage, true);
        Directory.CreateDirectory(stage);
        var root = Path.GetFullPath(stage) + Path.DirectorySeparatorChar;
        using (var zip = ZipFile.OpenRead(part))
            foreach (var e in zip.Entries)
            {
                ct.ThrowIfCancellationRequested();
                // never the Explorer-menu package, debug symbols, or anything that would land outside the staging folder
                if (e.FullName.EndsWith('/') || e.Name.EndsWith(".msix") || e.Name.EndsWith(".pdb")) continue;
                var dest = Path.GetFullPath(Path.Combine(stage, e.FullName));
                if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new SetupException("filee: isi arsip tidak aman (jalur di luar folder).");
                Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
                e.ExtractToFile(dest, true);
            }
        if (!File.Exists(Path.Combine(stage, Runtime.Exe("filee-cli")))) throw new SetupException("filee: isi arsip tidak seperti yang diharapkan.");
        var final = Path.Combine(Home, "filee");
        if (Directory.Exists(final)) Directory.Delete(final, true);
        Directory.Move(stage, final);
        File.Delete(part);  // extracted: the 180 MB zip must not linger
    }

    async Task InstallMatAnyoneAsync(CancellationToken ct)
    {
        var vendor = Path.Combine(Rembg, "vendor", "MatAnyone");
        if (Directory.Exists(Path.Combine(vendor, "matanyone"))) return;
        var stage = Path.Combine(Downloads, "matanyone-x");
        if (Directory.Exists(stage)) Directory.Delete(stage, true);
        var root = Path.GetFullPath(stage) + Path.DirectorySeparatorChar;
        foreach (var f in Setup.MatAnyoneFiles)
        {
            ct.ThrowIfCancellationRequested();
            var dest = Path.GetFullPath(Path.Combine(stage, f));
            if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new SetupException("MatAnyone: nama file tidak aman.");
            Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
            using var resp = await Http.GetAsync($"{_matBase}/{f}", HttpCompletionOption.ResponseHeadersRead, ct);
            resp.EnsureSuccessStatusCode();
            await using var fs = File.Create(dest);
            await resp.Content.CopyToAsync(fs, ct);
        }
        Directory.CreateDirectory(Path.GetDirectoryName(vendor)!);
        if (Directory.Exists(vendor)) Directory.Delete(vendor, true);
        Directory.Move(stage, vendor);
    }

    async Task PipInstallAsync(StorageProfile profile, HardwareInfo hw, Action<double> progress, CancellationToken ct)
    {
        var plan = Hardware.Plan(hw, profile);
        var locks = new List<string> { Path.Combine(Rembg, "requirements.photo.lock.txt") };
        var extra = new List<string> { plan.OnnxRuntime };
        if (profile == StorageProfile.Full) locks.Add(Path.Combine(Rembg, "requirements.video.lock.txt"));
        var total = locks.SelectMany(l => File.Exists(l) ? File.ReadAllLines(l) : Array.Empty<string>()).Count(l => l.Trim().Length > 0 && !l.StartsWith('#')) + extra.Count;
        if (total <= extra.Count) throw new SetupException("requirements.*.lock.txt kosong atau tidak ada.");
        int collecting = 0, downloading = 0;
        // --no-cache-dir: pip keeps no copy of the wheels it downloads (the user's disk is the scarce thing)
        var args = new List<string> { "-P", "-m", "pip", "install", "--no-cache-dir", "--disable-pip-version-check", "--progress-bar", "off" };
        foreach (var l in locks) { args.Add("-r"); args.Add(l); }
        args.AddRange(extra);
        // pip prints "Collecting <pkg>" for every pin first (metadata only, fast), then "Downloading <wheel>", then "Installing collected packages" for the unpack
        void Line(string line)
        {
            if (line.StartsWith("Collecting ")) progress(0.10 * Math.Min((double)++collecting / total, 1));
            else if (line.StartsWith("Downloading ") && !line.Contains(".metadata")) progress(0.10 + 0.70 * Math.Min((double)++downloading / total, 1));
            else if (line.StartsWith("Installing collected")) progress(0.85);
        }
        Check(await ExecAsync(Runtime.VenvPython(_env), args, lines: Line, ct: ct), "pip install gagal");
        if (plan.TorchIndex is { } index)
        {
            // PyTorch comes from its own index (the right wheel for the GPU) and without dependencies: those are already in the video lock
            progress(0.88);
            Check(await ExecAsync(Runtime.VenvPython(_env), new[] { "-P", "-m", "pip", "install", "--no-cache-dir", "--disable-pip-version-check", "--progress-bar", "off", "--no-deps",
                "--index-url", index, InstallPlan.TorchVersion, InstallPlan.TorchVisionVersion }, lines: Line, ct: ct), "pip install torch gagal");
        }
        progress(1);
    }

    // ---- plumbing

    /// <summary>One external program, cancellable. <c>watch</c>: a folder whose growing size is the progress (smart-rembg setup).</summary>
    async Task<ProcessOutcome> ExecAsync(string exe, IEnumerable<string> args, bool py = false, Action<string>? lines = null,
        (string Dir, long Total, Action<double> Progress)? watch = null, CancellationToken ct = default)
    {
        var env = Runtime.Environment_(_env);
        env["PYTHONPATH"] = Rembg;  // with -P: the scripts folder, never the caller's cwd
        env["NUMBA_CACHE_DIR"] = Path.Combine(Rembg, ".numba-cache");
        env["PIP_NO_CACHE_DIR"] = "1";
        var runner = new ProcessRunner(exe, args, env, stdoutLines: lines, stderrEvents: l => { lines?.Invoke(l); return null; }, captureStdout: true);
        using var poll = new CancellationTokenSource();
        var poller = watch is null ? Task.CompletedTask : Task.Run(async () =>
        {
            while (!poll.IsCancellationRequested) { watch.Value.Progress((double)DirSize(watch.Value.Dir) / watch.Value.Total); try { await Task.Delay(400, poll.Token); } catch (OperationCanceledException) { } }
        });
        using var reg = ct.Register(runner.Cancel);
        ProcessOutcome outcome;
        try { outcome = await runner.RunAsync(_ => { }); }
        catch (System.ComponentModel.Win32Exception e) { throw new SetupException($"Tidak bisa menjalankan {Path.GetFileName(exe)}: {e.Message}"); }
        finally { poll.Cancel(); await poller; }
        if (outcome.Cancelled || ct.IsCancellationRequested) throw new OperationCanceledException(ct);
        return outcome;
    }

    static void Check(ProcessOutcome o, string what)
    {
        if (o.ExitCode == 0) return;
        var why = o.StderrTail.Split('\n', StringSplitOptions.RemoveEmptyEntries).LastOrDefault()?.Trim() ?? $"kode {o.ExitCode?.ToString() ?? "sinyal"}";
        throw new SetupException($"{what}: {why}");
    }

    /// <summary>Bytes of a file, or of everything under a folder; 0 when it is not there (yet).</summary>
    public static long DirSize(string path)
    {
        try
        {
            if (File.Exists(path)) return new FileInfo(path).Length;
            return Directory.Exists(path) ? new DirectoryInfo(path).EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }).Sum(f => f.Length) : 0;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return 0; }
    }
}

public sealed record StorageUsage(long Filee = 0, long PhotoModel = 0, long Engine = 0, long Video = 0)
{
    public long Total => Filee + PhotoModel + Engine + Video;
}

/// <summary>Disk the PutaranFile runtime uses, and the two things the user can throw away to get it back.</summary>
public static class Storage
{
    /// <summary>Folders in site-packages that only the video module needs (PyTorch and what MatAnyone pulls in), matched by name or <c>name-</c>/<c>name_</c> prefix (dist-info).</summary>
    static readonly string[] VideoPackages = { "torch", "torchvision", "functorch", "torchgen", "sympy", "mpmath", "networkx", "omegaconf", "safetensors", "einops", "huggingface_hub", "hf_xet", "imageio", "yaml", "pyyaml", "antlr4", "nvidia" };

    static bool IsVideoPackage(string n) { n = n.ToLowerInvariant(); return VideoPackages.Any(p => n == p || n.StartsWith(p + "-") || n.StartsWith(p + "_") || n.StartsWith(p + ".")); }

    public static IEnumerable<string> VideoPaths(Env? env = null)
    {
        yield return Path.Combine(Runtime.Rembg(env), "vendor", "MatAnyone");
        yield return Path.Combine(Runtime.Rembg(env), "models", "matanyone");
        var site = Runtime.SitePackages(env);
        if (Directory.Exists(site)) foreach (var e in Directory.EnumerateFileSystemEntries(site).Where(e => IsVideoPackage(Path.GetFileName(e)))) yield return e;
    }

    /// <summary>Walks the files: call it off the UI thread.</summary>
    public static StorageUsage Usage(Env? env = null)
    {
        var video = VideoPaths(env).ToList();
        var site = Runtime.SitePackages(env);
        var torchPart = video.Where(p => p.StartsWith(site, StringComparison.OrdinalIgnoreCase)).Sum(SetupRunner.DirSize);
        var venv = SetupRunner.DirSize(Path.Combine(Runtime.Rembg(env), ".venv"));
        return new StorageUsage(SetupRunner.DirSize(Path.Combine(Runtime.Home(env), "filee")),
            SetupRunner.DirSize(Path.Combine(Runtime.Rembg(env), "models", "BiRefNet-general.onnx")), Math.Max(venv - torchPart, 0), video.Sum(SetupRunner.DirSize));
    }

    /// <summary>Only ever deletes inside the runtime home, and never through a link (a developer's <c>smart-rembg</c> may be a junction to a checkout with a 3 GB venv:
    /// that must survive a click on "Hapus").</summary>
    internal static void GuardedRemove(IEnumerable<string> paths, string home)
    {
        if (new DirectoryInfo(Path.Combine(home, "smart-rembg")).LinkTarget is not null)
            throw new SetupException("Folder smart-rembg di sini adalah tautan ke folder lain (checkout pengembang). Hapus isinya sendiri bila memang mau.");
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(home)) + Path.DirectorySeparatorChar;
        foreach (var p in paths)
        {
            if (!File.Exists(p) && !Directory.Exists(p)) continue;
            if (!Path.GetFullPath(p).StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new SetupException($"Menolak menghapus di luar folder PutaranFile: {p}");
            if (Directory.Exists(p)) Directory.Delete(p, true); else File.Delete(p);
        }
    }

    /// <summary>"Hapus modul Video": PyTorch, MatAnyone and its model. Remove BG for photos keeps working.</summary>
    public static void RemoveVideo(Env? env = null) => GuardedRemove(VideoPaths(env).ToList(), Runtime.Home(env));

    /// <summary>"Hapus semua AI": the venv, every model and MatAnyone. The scripts and filee stay, so conversions keep working.</summary>
    public static void RemoveAi(Env? env = null) =>
        GuardedRemove(new[] { ".venv", "models", "vendor", ".numba-cache" }.Select(d => Path.Combine(Runtime.Rembg(env), d)).ToList(), Runtime.Home(env));
}
