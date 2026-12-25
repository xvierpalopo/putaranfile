using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>Everything the screens show and drive. Screens rebuild themselves on <see cref="Changed"/> (cheap: a handful of rows), so there is no binding layer to get wrong.</summary>
sealed class AppModel
{
    public enum Phase { Idle, Running, Failed, Cancelled }

    public AppSettings Settings { get; }
    public JobCenter Jobs { get; }
    public HardwareInfo Hardware { get; private set; }
    public EngineStatus Status { get; private set; }
    /// <summary>The AI engines on disk, re-read together with <see cref="Status"/>.</summary>
    public InstalledEngines Installed { get; private set; }
    /// <summary>Where Remove BG is offered right now: the chosen pack and what is installed.</summary>
    public RemoveBgAccess Access => RemoveBgAccess.Resolve(Settings.Profile, Installed);
    public Phase SetupPhase { get; private set; }
    public double SetupProgress { get; private set; }
    public string SetupLabel { get; private set; } = "";
    public string? SetupError { get; private set; }
    public bool ShowQuickSetup { get; set; }
    public string? Notice { get; private set; }
    public string? StorageNote { get; private set; }
    public StorageUsage? Usage { get; private set; }
    public bool UsageLoading { get; private set; }
    /// <summary>Copies in app data that the app package already carries (found after an upgrade from v0.2.0). Offered for cleanup, never deleted by itself.</summary>
    public List<Duplicate> Duplicates { get; private set; } = new();
    public List<string> Pending { get; private set; } = new();
    public bool MenuInstalled { get; private set; }
    public string? LoginNote { get; private set; }
    public Action OpenControlCenter { get; set; } = () => { };  // wired by the app: the tray menu, the popover and a second launch open the same window
    public bool ShortcutRecording { get; set; }  // the Control Center is listening for a new shortcut: the old one must not fire meanwhile
    public void Refresh() => Raise();
    public string? ShortcutNote { get; set; }  // set by the app when the global shortcut could not be registered
    public Action TestDonut { get; set; } = () => { };  // wired by the app: shows the interactive sample Donut at the cursor
    public event Action? Changed;

    readonly Env _env = Env.Real;
    readonly SetupRunner _setup;
    CancellationTokenSource? _setupCts;
    readonly Action<Action> _ui;

    public AppModel(AppSettings settings, JobCenter jobs, SetupRunner? setup = null, Action<Action>? ui = null)
    {
        Settings = settings; Jobs = jobs; _setup = setup ?? new SetupRunner();
        _ui = ui ?? (a => System.Windows.Application.Current.Dispatcher.BeginInvoke(a));
        Hardware = Core.Hardware.Detect(settings.Device);
        Status = Setup.Status(settings.Profile, _env); Installed = Setup.InstalledEngines(_env);
        ShowQuickSetup = !settings.HasCompletedOnboarding;
        jobs.Changed += () => _ui(() => Changed?.Invoke());
        MenuInstalled = OperatingSystem.IsWindows() && ExplorerMenu.IsInstalled(new HkcuRegistry());
        if (OperatingSystem.IsWindows()) Settings.LaunchAtLogin = LoginItem.IsEnabled(new HkcuRegistry());  // the registry is the truth (Task Manager's Startup tab can switch it off too)
        Theme.Apply(Settings);
        ScanDuplicates();  // once at startup; the hashes are cached, so a later launch costs nothing
    }

    public void ScanDuplicates() => _ = Task.Run(() => { var d = Storage.Duplicates(_env); _ui(() => { if (d.Count == 0 && Duplicates.Count == 0) return; Duplicates = d; Raise(); }); });

    /// <summary>An NVIDIA PC running a package whose PyTorch is the CPU build: the optional one-click CUDA upgrade of the Video module.</summary>
    public bool CanUpgradeCuda => Hardware.Vendor == "nvidia" && File.Exists(Runtime.BundledPython(_env)) && !SetupRunner.VideoIsCuda(_env);

    public bool SetupRunning => SetupPhase == Phase.Running;
    void Raise() => Changed?.Invoke();

    public void Save()
    {
        try { Settings.Save(Runtime.Settings(_env)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Notice = "Pengaturan tidak bisa disimpan: " + e.Message; }
    }

    /// <summary>Any setting changed on screen: save it, and re-read what depends on it (the profile decides what "ready" means, the device decides the card).</summary>
    public void Edit(Action<AppSettings> change)
    {
        change(Settings); Save();
        Theme.Apply(Settings);
        Hardware = Core.Hardware.Detect(Settings.Device);
        if (!SetupRunning) ReadDisk();
        Raise();
    }

    void ReadDisk() { Status = Setup.Status(Settings.Profile, _env); Installed = Setup.InstalledEngines(_env); }
    public void RefreshStatus() { if (!SetupRunning) ReadDisk(); Raise(); }

    /// <summary>"Simpan &amp; Siapkan Engine" (install) or "Simpan &amp; Lewati Dulu".</summary>
    public void FinishQuickSetup(bool install)
    {
        Settings.HasCompletedOnboarding = true; Save();
        ShowQuickSetup = false;
        ReadDisk();
        if (install && Status.CanPrepare) StartSetup();
        Raise();
    }

    public void StartSetup() => RunSetup((r, report, ct) => r.RunAsync(Settings.Profile, report, ct));

    /// <summary>"Upgrade Video ke Akselerasi CUDA": same progress card and Cancel as the setup.</summary>
    public void UpgradeVideoToCuda() => RunSetup((r, report, ct) => r.UpgradeVideoToCudaAsync(report, ct));

    void RunSetup(Func<SetupRunner, Action<double, string>, CancellationToken, Task> work)
    {
        if (SetupRunning) return;
        SetupPhase = Phase.Running; SetupProgress = 0; SetupLabel = "Memulai"; SetupError = null;
        _setupCts = new CancellationTokenSource();
        var cts = _setupCts; var profile = Settings.Profile;
        var runner = new SetupRunner(_env, hardware: mode => Core.Hardware.Detect(Settings.Device));
        _ = Task.Run(async () =>
        {
            try
            {
                await work(runner, (p, label) => _ui(() => { if (SetupPhase == Phase.Running && SetupLabel != "Membatalkan") { SetupProgress = Math.Max(SetupProgress, p); SetupLabel = label; Raise(); } }), cts.Token);
                _ui(() => SetupPhase = Phase.Idle);
            }
            catch (OperationCanceledException) { _ui(() => SetupPhase = Phase.Cancelled); }
            catch (Exception e) { _ui(() => { SetupPhase = Phase.Failed; SetupError = e.Message; }); }
            _ui(() => { Status = Setup.Status(profile, _env); Installed = Setup.InstalledEngines(_env); Raise(); });
        });
        Raise();
    }

    public void CancelSetup() { if (SetupRunning) { SetupLabel = "Membatalkan"; _setupCts?.Cancel(); Raise(); } }

    // ---- files

    /// <summary>Remove BG on photos and videos (right-click menu, tray drop); the video format and edge mode come from Pengaturan. A file the pack or the installed engines do not cover
    /// never becomes a job that is bound to fail: false = something was refused, and <see cref="Notice"/> says why.</summary>
    public bool Add(IEnumerable<string> files)
    {
        var list = files.ToList(); var access = Access;
        var refused = list.Select(FileClasses.MediaOf).Where(m => m is { } k && !access.Allows(k)).Select(m => m!.Value).Distinct().ToList();
        var skipped = Jobs.SubmitRemoveBg(list.Where(f => FileClasses.MediaOf(f) is not { } m || access.Allows(m)), Settings);
        var why = refused.Select(m => RemoveBgAccess.WhyNot(m, Settings.Profile, Installed)).Where(w => w is not null).ToList();
        if (skipped.Count > 0) why.Add($"{skipped.Count} file dilewati: hanya foto dan video.");
        Notice = why.Count == 0 ? null : string.Join(" ", why);
        Raise();
        return refused.Count == 0;
    }

    /// <summary>A drop on the Popover: show what can be done with it (the same Slices as the Donut) instead of guessing.</summary>
    public void Stage(IEnumerable<string> files)
    {
        Pending = files.ToList();
        Notice = SlicePlanner.Slices(Side.A, Pending, Settings, Access).Count == 0 ? "Belum ada aksi untuk jenis file ini." : null;
        Raise();
    }

    public void ClearPending() { Pending = new(); Raise(); }

    /// <summary>A Slice or a chip was chosen for <paramref name="files"/>: run it, and remember it so the favourite conversions move up on Side A.</summary>
    public void Choose(Slice s, IReadOnlyList<string> files)
    {
        var cls = SlicePlanner.PrimaryClass(files);
        var use = files.ToList();
        if (s.Action.Kind == ActionKind.Convert)  // same kind of file as the Donut offered, and not already in the target format
        {
            use = files.Where(f => FileClasses.Of(f) == cls && FileClasses.Format(f) != s.Action.Target).ToList();
            if (cls is { } c) { Settings.Usage.Record(c, s.Action.Target!); Save(); }
        }
        var skipped = Jobs.Submit(use, s.Action, s.Preset, Settings);
        var n = files.Count - use.Count + skipped.Count;
        Notice = n == 0 ? null : $"{n} file dilewati: jenisnya tidak cocok untuk {s.Title}.";
        Pending = new();
        Raise();
    }

    // ---- storage

    public void RefreshUsage()
    {
        UsageLoading = true; Raise();
        _ = Task.Run(() => { var u = Storage.Usage(_env); _ui(() => { Usage = u; UsageLoading = false; Raise(); }); });
    }

    public void Remove(Action action, string what)
    {
        try { action(); StorageNote = $"{what} dihapus."; } catch (Exception e) when (e is SetupException or IOException or UnauthorizedAccessException) { StorageNote = e.Message; }
        ReadDisk();
        RefreshUsage(); ScanDuplicates();
    }

    public void CleanDuplicates() { var d = Duplicates; Remove(() => Storage.RemoveDuplicates(d, _env), "Salinan ganda"); }

    public void RemoveVideo() => Remove(() => Storage.RemoveVideo(_env), "Modul Video");
    public void RemoveAi() => Remove(() => Storage.RemoveAi(_env), "Semua mesin dan model AI");

    // ---- Launch at Login

    /// <summary>One value under HKCU\...\Run that starts the exe with <c>--background</c>: no admin rights, nothing machine-wide.</summary>
    public void SetLaunchAtLogin(bool on)
    {
        LoginNote = null;
        try
        {
            var reg = new HkcuRegistry();
            if (on) LoginItem.Enable(reg, Environment.ProcessPath!); else LoginItem.Disable(reg);
            Settings.LaunchAtLogin = LoginItem.IsEnabled(reg); Save();
        }
        catch (Exception e) when (e is ArgumentException or UnauthorizedAccessException or System.Security.SecurityException or IOException) { LoginNote = "Gagal mengubah mulai-saat-login: " + e.Message; }
        Raise();
    }

    // ---- Explorer menu

    public void SetMenu(bool on)
    {
        try
        {
            var reg = new HkcuRegistry();
            if (on) ExplorerMenu.Install(reg, Environment.ProcessPath!); else ExplorerMenu.Uninstall(reg);
            MenuInstalled = ExplorerMenu.IsInstalled(reg);
            Notice = on ? "Menu klik kanan terpasang. Di Windows 11 ada di \"Show more options\"." : "Menu klik kanan dihapus.";
        }
        catch (Exception e) when (e is ArgumentException or UnauthorizedAccessException or System.Security.SecurityException) { Notice = e.Message; }
        Raise();
    }
}
