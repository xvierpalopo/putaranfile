using System.IO.Compression;
using System.Text.Json;

namespace PutaranFile.Core;

/// <summary>One Job: one Action on one file (Merge and ZIP: on several, one result).</summary>
public sealed class Job
{
    public Guid Id { get; } = Guid.NewGuid();
    public IReadOnlyList<string> Inputs { get; }
    public JobAction Action { get; }
    public VideoPreset Preset { get; }
    public EdgeMode Edge { get; }
    public CompressLevel Level { get; }
    public string? OutputDir { get; }
    public DeviceMode Device { get; }
    public JobState State { get; set; } = JobState.Queued;
    public string Stage { get; set; } = "";
    public double Pct { get; set; }
    public DateTime? StartedAt { get; set; }

    public Job(IReadOnlyList<string> inputs, JobAction action, VideoPreset preset = VideoPreset.WebmAlpha, EdgeMode edge = EdgeMode.Standar,
               CompressLevel level = CompressLevel.Seimbang, string? outputDir = null, DeviceMode device = DeviceMode.Auto)
    { Inputs = inputs; Action = action; Preset = preset; Edge = edge; Level = level; OutputDir = outputDir; Device = device; }

    public Job(string input, JobAction action, VideoPreset preset = VideoPreset.WebmAlpha, EdgeMode edge = EdgeMode.Standar,
               CompressLevel level = CompressLevel.Seimbang, string? outputDir = null, DeviceMode device = DeviceMode.Auto)
        : this(new[] { input }, action, preset, edge, level, outputDir, device) { }

    public string Input => Inputs[0];
    public Media? Media => Action.Kind == ActionKind.RemoveBg ? Action.Media : null;
    public Engine Engine => Compress.EngineOf(this);
    /// <summary>Only Remove BG reports steady progress from the start; the others spin until their tool reports its first fraction.</summary>
    public bool IsIndeterminate => Engine != Engine.Rembg && Pct == 0;

    public string Verb => Action.Kind switch
    {
        ActionKind.RemoveBg => "Memproses", ActionKind.Convert => Action.Target == "folder" ? "Mengekstrak" : "Mengonversi",
        ActionKind.Compress or ActionKind.Zip => "Mengompres", _ => "Menggabung",
    };
    public string Title => Action.Kind switch
    {
        ActionKind.RemoveBg => Action.Media == Core.Media.Video ? $"Remove BG · {Preset.ShortTitle()}" : "Remove BG",
        ActionKind.Convert => Action.Target == "folder" ? "Extract" : $"Ke {FormatCatalog.Title(Action.Target!)}",
        ActionKind.Compress => $"Kompres · {Level.Title()}",
        ActionKind.Merge => "Merge PDF",
        _ => "Kompres ZIP",
    };

    /// <summary>Remaining seconds, linear extrapolation; null until there is enough progress to be honest about it.</summary>
    public TimeSpan? Eta(DateTime? now = null) =>
        State == JobState.Running && !IsIndeterminate && Pct is >= 8 and < 100 && StartedAt is { } s ? ((now ?? DateTime.UtcNow) - s) * ((100 - Pct) / Pct) : null;
}

/// <param name="Argument">Value for <c>-o</c> (a file for photo, a stem for video, the staging folder for the rest).</param>
/// <param name="Files">What the sidecar will write (a guess for filee, which names its own file).</param>
public sealed record OutputPlan(string Argument, string[] Files);

public static class OutputNaming
{
    /// <summary><c>&lt;name&gt;_removebg[ n]</c> next to the source (or in <paramref name="outputDir"/>); never overwrites an existing file.</summary>
    public static OutputPlan Plan(string input, Media media, VideoPreset preset, string? outputDir = null, Func<string, bool>? exists = null)
    {
        exists ??= p => File.Exists(p);
        var dir = outputDir ?? Path.GetDirectoryName(Path.GetFullPath(input))!;
        var name = Path.GetFileNameWithoutExtension(input);
        for (var n = 1; ; n++)
        {
            var b = $"{name}_removebg" + (n == 1 ? "" : $" {n}");
            var files = new[] { Path.Combine(dir, media == Media.Photo ? b + ".png" : $"{b}_{preset.Suffix()}.{preset.Extension()}") };
            if (!files.Any(exists)) return new OutputPlan(media == Media.Photo ? files[0] : Path.Combine(dir, b), files);
        }
    }

    /// <summary>Where a Job writes. Everything but Remove BG works in a hidden staging folder next to the destination (see <see cref="Filee.StagingDir"/>).</summary>
    public static OutputPlan Plan(Job job)
    {
        if (job.Action.Kind == ActionKind.RemoveBg) return Plan(job.Input, job.Action.Media!.Value, job.Preset, job.OutputDir);
        var dest = job.OutputDir ?? Path.GetDirectoryName(Path.GetFullPath(job.Input.TrimEnd('\\', '/')))!;
        var staging = Filee.StagingDir(job, dest);
        var exact = job.Engine is Engine.Ffmpeg or Engine.Zip;
        return new OutputPlan(staging, new[] { Path.Combine(exact ? staging : dest, Compress.OutputName(job)) });
    }
}

/// <summary>The official <c>filee</c> CLI, used as-is. It prints one JSON document at the end, not events.</summary>
public static class Filee
{
    /// <summary>filee leaves a half-written file behind when it is killed. So it writes into this hidden folder next to the destination;
    /// only a finished result is moved out, and the folder always goes.</summary>
    public const string StagingPrefix = ".putaranfile-";

    public static string StagingDir(Job job, string destination) => Path.Combine(destination, StagingPrefix + job.Id.ToString("N")[..8]);

    /// <summary>Moves finished outputs from <paramref name="staging"/> into <paramref name="destination"/> as <c>name.ext</c>, <c>name (2).ext</c>, … (never replaces
    /// anything), then deletes staging. <c>Error</c> is set if some output could not be moved.</summary>
    public static (List<string> Moved, string? Error) Promote(IEnumerable<string> outputs, string staging, string destination)
    {
        var moved = new List<string>();
        string? problem = null;
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(staging)) + Path.DirectorySeparatorChar;
        foreach (var o in outputs)
        {
            var src = Path.GetFullPath(o);
            if (!src.StartsWith(root, StringComparison.OrdinalIgnoreCase)) { problem ??= $"Hasil di luar folder kerja: {o}"; continue; }
            var isDir = Directory.Exists(src);
            var b = Path.GetFileNameWithoutExtension(src.TrimEnd('\\', '/')); var ext = isDir ? "" : Path.GetExtension(src);
            var n = 1; string dst;
            do dst = Path.Combine(destination, n++ == 1 ? Path.GetFileName(src.TrimEnd('\\', '/')) : $"{b} ({n - 1}){ext}");
            while (File.Exists(dst) || Directory.Exists(dst));
            try { if (isDir) Directory.Move(src, dst); else File.Move(src, dst); moved.Add(dst); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { problem ??= $"{Path.GetFileName(src)}: {e.Message}"; }
        }
        Discard(staging);
        return (moved, problem);
    }

    /// <summary>Removes a staging folder, and only a staging folder.</summary>
    public static void Discard(string staging)
    {
        if (!Path.GetFileName(staging.TrimEnd('\\', '/')).StartsWith(StagingPrefix, StringComparison.Ordinal)) return;
        try { if (Directory.Exists(staging)) Directory.Delete(staging, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// <summary>The Job's outcome from <c>filee --json</c> stdout. The exit code is not trusted: <c>state</c> and <c>outputs</c> decide. Null when there is no JSON document at all.</summary>
    public static JobEvent? Event(string stdout)
    {
        int a = stdout.IndexOf('{'), b = stdout.LastIndexOf('}');
        if (a < 0 || b <= a) return null;
        try
        {
            using var doc = JsonDocument.Parse(stdout[a..(b + 1)]);
            if (!doc.RootElement.TryGetProperty("files", out var files) || files.ValueKind != JsonValueKind.Array) return new JobEvent(EventKind.Error, Code: "E_CONVERT", Message: "Tidak ada file yang dikonversi.");
            var outputs = new List<string>(); string? why = null;
            foreach (var f in files.EnumerateArray())
            {
                var state = f.TryGetProperty("state", out var s) ? s.GetString() : null;
                if (state == "done" && f.TryGetProperty("outputs", out var o) && o.ValueKind == JsonValueKind.Array) outputs.AddRange(o.EnumerateArray().Select(x => x.GetString()!).Where(x => x is not null));
                else why ??= f.TryGetProperty("error", out var e) && e.ValueKind == JsonValueKind.String ? e.GetString() : state is null ? null : $"Hasil: {state}";
            }
            return outputs.Count > 0 ? new JobEvent(EventKind.Done, Outputs: outputs.ToArray()) : new JobEvent(EventKind.Error, Code: "E_CONVERT", Message: why ?? "Tidak ada file yang dikonversi.");
        }
        catch (JsonException) { return null; }
    }
}

public sealed class ToolMissing : Exception
{
    public ToolMissing(string name) : base($"{name} belum terpasang. Buka ikon ⊚ di tray, lalu tekan Siapkan Engine (atau pasang lewat winget bila itu ffmpeg).") { }
}

/// <summary>How a Job becomes a process (or an in-process zip).</summary>
public static class Sidecar
{
    public static List<string> Arguments(Job job, OutputPlan plan)
    {
        var device = job.Device == DeviceMode.Auto ? new List<string>() : new List<string> { "--device", job.Device.Wire() };  // auto is smart-rembg's own default
        switch (job.Engine)
        {
            case Engine.Rembg when job.Action.Media == Media.Photo:
                return new List<string> { "-P", "-m", "smart_rembg", "photo", job.Input, "-o", plan.Argument, "--edge-mode", job.Edge.Wire() }.Concat(device).ToList();
            case Engine.Rembg:
                return new List<string> { "-P", "-m", "smart_rembg", "video", job.Input, "-o", plan.Argument, "--format", job.Preset.Wire(), "--edge-mode", job.Edge.Wire() }.Concat(device).ToList();
            case Engine.Ffmpeg: return Compress.FfmpegArguments(job, plan.Files[0]);
            default: return Compress.FileeArguments(job, plan.Argument);
        }
    }

    /// <summary>The process that runs <paramref name="job"/>. Throws <see cref="ToolMissing"/> when its program is not there.</summary>
    public static IJobRunner Runner(Job job, OutputPlan plan, Env? env = null)
    {
        var e = Runtime.Environment_(env);
        switch (job.Engine)
        {
            case Engine.Rembg:
                // the interpreter that has what THIS job needs (the bundled Python, or a v0.2.0 venv for video)
                var video = job.Action.Media == Media.Video;
                var eng = Runtime.Engine(Setup.EngineMarkers(video ? StorageProfile.Full : StorageProfile.Photo), env) ?? throw new ToolMissing(Runtime.Bundled(env) is null ? "smart-rembg" : video ? "mesin AI Video" : "mesin AI Foto");
                // with -P: the scripts folder (+ the Video module's folder), never the caller's cwd
                e["PYTHONPATH"] = string.Join(Path.PathSeparator, new[] { Runtime.ScriptsDir(env) }.Concat(eng.Site.Where(Directory.Exists)));
                e["NUMBA_CACHE_DIR"] = Path.Combine(Runtime.Rembg(env), ".numba-cache");
                return new ProcessRunner(eng.Python, Arguments(job, plan), e);
            case Engine.Filee:
                if (!File.Exists(Runtime.FileeCli(env))) throw new ToolMissing("filee");
                var fileeProgress = new FileeProgress();
                return new ProcessRunner(Runtime.FileeCli(env), Arguments(job, plan), e, captureStdout: true, stderrEvents: fileeProgress.Event);
            case Engine.Ffmpeg:
                var ff = Runtime.Ffmpeg(env) ?? throw new ToolMissing("ffmpeg");
                return new ProcessRunner(ff, Arguments(job, plan), e, stderrEvents: new FFmpegProgress().Event);
            default: return new ZipRunner(job, plan);
        }
    }

    /// <summary>How a Job that printed no events of its own ended: filee's JSON document, or the result file of ffmpeg and zip. Null for Remove BG (its events say it).</summary>
    public static JobEvent? EventFor(Job job, OutputPlan plan, ProcessOutcome o)
    {
        switch (job.Engine)
        {
            case Engine.Rembg: return null;
            case Engine.Filee: return Filee.Event(o.Stdout);
            default:
                var made = plan.Files.Where(File.Exists).ToArray();
                if (o.ExitCode == 0 && made.Length > 0) return new JobEvent(EventKind.Done, Outputs: made);
                // the last line that is not a `-progress` key=value pair
                var why = o.StderrTail.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => l.Trim()).LastOrDefault(l => !System.Text.RegularExpressions.Regex.IsMatch(l, "^[a-z_0-9]+="));
                return new JobEvent(EventKind.Error, Code: "E_TOOL", Message: why ?? $"Proses berhenti tanpa hasil (kode {o.ExitCode?.ToString() ?? "?"}).");
        }
    }
}

/// <summary>filee prints <c>{"event":"progress","fraction":0..1}</c> lines on stderr.</summary>
public sealed class FileeProgress { public JobEvent? Event(string line) => line.StartsWith('{') ? JobEvent.Decode(line) : null; }

/// <summary>Kompres ZIP, in-process (no zip.exe on Windows): the selection into one archive; no <c>.DS_Store</c>, never our own staging.</summary>
public sealed class ZipRunner : IJobRunner
{
    readonly Job _job; readonly OutputPlan _plan; readonly CancellationTokenSource _cts = new();
    public ZipRunner(Job job, OutputPlan plan) { _job = job; _plan = plan; }
    public void Cancel() => _cts.Cancel();

    public Task<ProcessOutcome> RunAsync(Action<JobEvent> onEvent) => Task.Run(() =>
    {
        var target = _plan.Files[0];
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            using (var zip = ZipFile.Open(target, ZipArchiveMode.Create))
                foreach (var input in _job.Inputs)
                {
                    var root = Path.GetDirectoryName(Path.GetFullPath(input.TrimEnd('\\', '/')))!;
                    var files = Directory.Exists(input) ? Directory.EnumerateFiles(input, "*", SearchOption.AllDirectories) : new[] { input };
                    foreach (var f in files)
                    {
                        _cts.Token.ThrowIfCancellationRequested();
                        if (f.Contains(Filee.StagingPrefix, StringComparison.Ordinal) || Path.GetFileName(f).Equals("desktop.ini", StringComparison.OrdinalIgnoreCase)) continue;
                        zip.CreateEntryFromFile(f, Path.GetRelativePath(root, f).Replace('\\', '/'), CompressionLevel.Optimal);
                    }
                }
            return new ProcessOutcome(0, false, "", "");
        }
        catch (OperationCanceledException) { return new ProcessOutcome(null, true, "", ""); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return new ProcessOutcome(1, false, "", e.Message); }
    });
}

public static class Scheduler
{
    /// <summary>FIFO. Max <paramref name="maxActive"/> at once; a video runs alone (RAM/GPU), and nothing starts while one runs.</summary>
    public static Job? NextToStart(IReadOnlyList<Job> queued, IReadOnlyList<Job> running, int maxActive = 2)
    {
        if (queued.Count == 0) return null;
        var head = queued[0];
        if (running.Any(j => j.Media == Media.Video)) return null;
        if (head.Media == Media.Video) return running.Count == 0 ? head : null;
        return running.Count < maxActive ? head : null;
    }
}

public sealed record RecentItem(Guid Id, string Name, string[] Outputs, DateTime Date, bool Ok, string? Detail, string? Label);

public sealed class RecentStore
{
    public const int Limit = 20;
    readonly string? _path;
    public List<RecentItem> Items { get; private set; }

    /// <summary>null path = in memory only (tests).</summary>
    public RecentStore(string? path)
    {
        _path = path;
        try { Items = path is not null && File.Exists(path) ? JsonSerializer.Deserialize<List<RecentItem>>(File.ReadAllText(path)) ?? new() : new(); }
        catch (Exception e) when (e is IOException or JsonException) { Items = new(); }
    }

    public void Add(RecentItem item)
    {
        Items = Items.Prepend(item).Take(Limit).ToList();
        if (_path is null) return;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(_path))!);
            File.WriteAllText(_path + ".tmp", JsonSerializer.Serialize(Items));
            File.Move(_path + ".tmp", _path, overwrite: true);
        }
        catch (IOException) { }  // the list is a convenience: never fail a Job over it
    }
}

/// <summary>Queue + state of Jobs. Every state change happens through <c>post</c> (the UI thread in the app, inline in tests), under one lock.</summary>
public sealed class JobCenter
{
    /// <summary>What a finished Job came to (tests and callers that only need the outcome).</summary>
    public sealed record Result(bool Ok, string? Detail, string[] Outputs);

    readonly RecentStore _store;
    readonly int _maxActive;
    readonly Func<Job, OutputPlan, IJobRunner> _makeRunner;
    readonly Action<Action> _post;
    readonly object _gate = new();
    readonly List<Job> _jobs = new();
    readonly Dictionary<Guid, IJobRunner> _runners = new();
    readonly Dictionary<Guid, JobEvent> _terminal = new();

    public JobCenter(RecentStore store, Func<Job, OutputPlan, IJobRunner> makeRunner, int maxActive = 2, Action<Action>? post = null)
    {
        _store = store; _makeRunner = makeRunner; _maxActive = maxActive;
        var ctx = SynchronizationContext.Current;
        _post = post ?? (ctx is null ? a => a() : a => ctx.Post(_ => a(), null));
    }

    public IReadOnlyList<Job> Jobs { get { lock (_gate) return _jobs.ToList(); } }
    public IReadOnlyList<RecentItem> Recent { get { lock (_gate) return _store.Items.ToList(); } }
    /// <summary>Anything changed: queue, progress or Recent (the UI redraws).</summary>
    public event Action? Changed;
    public event Action<Job>? Started;
    public event Action<Job, RecentItem>? Finished;

    /// <summary>Queues one Job per file the Action applies to (Merge and ZIP: one Job for all of them); returns the files it skipped.</summary>
    public List<string> Submit(IEnumerable<string> files, JobAction action, VideoPreset preset, AppSettings s)
    {
        var list = files.ToList();
        Job Make(IReadOnlyList<string> f) => new(f, action, preset, s.Edge, s.Compress, s.OutputFolder, s.Device);
        var skipped = new List<string>();
        lock (_gate)
        {
            switch (action.Kind)
            {
                case ActionKind.Merge:
                    var pdfs = list.Where(f => FileClasses.Of(f) == FileClass.Pdf).ToList();
                    skipped = list.Where(f => FileClasses.Of(f) != FileClass.Pdf).ToList();
                    if (pdfs.Count > 1) _jobs.Add(Make(pdfs)); else skipped = list;
                    break;
                case ActionKind.Zip:
                    if (list.Select(f => Path.GetDirectoryName(Path.GetFullPath(f.TrimEnd('\\', '/')))).Distinct().Count() == 1) _jobs.Add(Make(list)); else skipped = list;
                    break;
                default:
                    foreach (var f in list)
                    {
                        if (action.Kind == ActionKind.RemoveBg && FileClasses.MediaOf(f) != action.Media) { skipped.Add(f); continue; }
                        if (action.Kind == ActionKind.Compress && !Compress.Supports(f)) { skipped.Add(f); continue; }
                        _jobs.Add(Make(new[] { f }));
                    }
                    break;
            }
        }
        Pump();
        return skipped;
    }

    /// <summary>Remove BG on whatever mix of photos and videos was given; returns the files that are neither.</summary>
    public List<string> SubmitRemoveBg(IEnumerable<string> files, AppSettings s)
    {
        var list = files.ToList();
        foreach (var m in new[] { Media.Photo, Media.Video }) Submit(list.Where(f => FileClasses.MediaOf(f) == m), JobAction.RemoveBg(m), s.Video, s);
        return list.Where(f => FileClasses.MediaOf(f) is null).ToList();
    }

    public void Cancel(Guid id)
    {
        IJobRunner? r = null;
        lock (_gate)
        {
            var i = _jobs.FindIndex(j => j.Id == id);
            if (i < 0) return;
            if (!_runners.TryGetValue(id, out r)) _jobs.RemoveAt(i);  // queued: never started, nothing to kill
        }
        r?.Cancel();
        Changed?.Invoke();
    }

    public void CancelAll() { foreach (var j in Jobs) Cancel(j.Id); }

    /// <summary>Resolves when nothing is queued or running (tests, and the app's exit path).</summary>
    public async Task WhenIdle(TimeSpan? timeout = null)
    {
        var until = DateTime.UtcNow + (timeout ?? TimeSpan.FromSeconds(30));
        while (DateTime.UtcNow < until) { lock (_gate) if (_jobs.Count == 0) return; await Task.Delay(20); }
        throw new TimeoutException("jobs still running");
    }

    void Pump()
    {
        while (true)
        {
            Job? next;
            lock (_gate) next = Scheduler.NextToStart(_jobs.Where(j => j.State == JobState.Queued).ToList(), _jobs.Where(j => j.State == JobState.Running).ToList(), _maxActive);
            if (next is null) break;
            Start(next);
        }
        Changed?.Invoke();
    }

    void Start(Job job)
    {
        var plan = OutputNaming.Plan(job);
        IJobRunner runner;
        try
        {
            if (job.Engine != Engine.Rembg) { var d = Directory.CreateDirectory(plan.Argument); d.Attributes |= FileAttributes.Hidden; }
            runner = _makeRunner(job, plan);
        }
        catch (Exception e) when (e is ToolMissing or IOException or UnauthorizedAccessException)
        {
            Filee.Discard(plan.Argument);
            lock (_gate) job.State = JobState.Failed;
            Finish(job.Id, plan, null, e.Message);
            return;
        }
        lock (_gate) { _runners[job.Id] = runner; job.State = JobState.Running; job.StartedAt = DateTime.UtcNow; }
        Started?.Invoke(job);
        var id = job.Id;
        _ = Task.Run(async () =>
        {
            try
            {
                var outcome = await runner.RunAsync(e => _post(() => Apply(e, id)));  // events and the final outcome stay in order
                _post(() => Finish(id, plan, outcome, null));
            }
            catch (Exception e) { _post(() => Finish(id, plan, null, e.Message)); }
        });
    }

    void Apply(JobEvent e, Guid id)
    {
        lock (_gate)
        {
            var job = _jobs.Find(j => j.Id == id);
            if (job is null) return;
            switch (e.Kind)
            {
                case EventKind.Progress: job.Stage = e.Stage; job.Pct = Math.Max(job.Pct, e.Pct); break;  // never goes backwards
                case EventKind.Done or EventKind.Error or EventKind.Cancelled: _terminal[id] = e; break;
            }
        }
        Changed?.Invoke();
    }

    void Finish(Guid id, OutputPlan plan, ProcessOutcome? outcome, string? failure)
    {
        Job job; RecentItem item; bool cancelled;
        lock (_gate)
        {
            var found = _jobs.Find(j => j.Id == id);
            if (found is null) return;
            job = found;
            _terminal.Remove(id, out var ev);
            if (ev is null && outcome is { Cancelled: false }) ev = Sidecar.EventFor(job, plan, outcome);  // filee: one JSON document, not events
            _runners.Remove(id);
            string? detail = null; var ok = false; var outputs = plan.Files;
            switch (ev?.Kind)
            {
                case EventKind.Done: ok = true; outputs = ev.Outputs ?? Array.Empty<string>(); break;
                case EventKind.Error: detail = ev.Message; break;
                case EventKind.Cancelled: break;
                default:
                    if (outcome?.Cancelled == true) break;
                    detail = failure ?? (outcome?.StderrTail.Split('\n', StringSplitOptions.RemoveEmptyEntries).LastOrDefault()?.Trim()) ?? $"Proses berhenti tanpa hasil (kode {outcome?.ExitCode?.ToString() ?? "?"})";
                    break;
            }
            cancelled = outcome?.Cancelled == true || ev?.Kind == EventKind.Cancelled;
            if (job.Engine != Engine.Rembg)  // finished results leave staging; a cancelled or failed run leaves nothing at all
            {
                var dest = job.OutputDir ?? Path.GetDirectoryName(Path.GetFullPath(job.Input.TrimEnd('\\', '/')))!;
                if (ok && Compress.NoGain(job, outputs) is { } why) { ok = false; detail = why; Filee.Discard(plan.Argument); }
                else if (ok)
                {
                    var r = Filee.Promote(outputs, plan.Argument, dest);
                    outputs = r.Moved.ToArray();
                    if (r.Error is { } err) { if (r.Moved.Count == 0) ok = false; detail = err; }
                }
                else Filee.Discard(plan.Argument);
            }
            else if (!ok) SweepPartials(plan);
            _jobs.Remove(job);
            item = new RecentItem(Guid.NewGuid(), Path.GetFileName(job.Input.TrimEnd('\\', '/')), outputs, DateTime.Now, ok, detail, job.Title);
            if (ok || !cancelled) _store.Add(item);
        }
        if (item.Ok || !cancelled) Finished?.Invoke(job, item);
        Pump();
    }

    /// <summary>The Windows app ends a job by closing its Job Object (a hard kill), so Python never gets to delete its <c>.partial</c>: do it here.</summary>
    static void SweepPartials(OutputPlan plan)
    {
        foreach (var f in plan.Files)
            try
            {
                var dir = Path.GetDirectoryName(f)!;
                var stem = Path.GetFileNameWithoutExtension(f);
                if (Directory.Exists(dir)) foreach (var p in Directory.EnumerateFiles(dir, stem + "*.partial")) File.Delete(p);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
