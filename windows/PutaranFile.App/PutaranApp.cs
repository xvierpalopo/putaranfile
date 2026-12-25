using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>The popover's window: borderless, a soft shadow, closes itself when it loses focus (except while a file dialog is open).</summary>
sealed class PopoverWindow : Window
{
    public PopoverView View { get; }
    public bool Modal { get; set; }

    public PopoverWindow(AppModel m)
    {
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ShowInTaskbar = false; Topmost = true; ResizeMode = ResizeMode.NoResize; SizeToContent = SizeToContent.WidthAndHeight;
        View = new PopoverView(m) { Margin = new Thickness(14), Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 3, Opacity = 0.35, Color = Colors.Black } };
        View.Owner = () => this; View.Modal = on => Modal = on;
        Content = View;
        Deactivated += (_, _) => { if (!Modal) HideNow(); };
        SourceInitialized += (_, _) => Win32.RoundCorners(this);
    }

    public void Toggle()
    {
        if (IsVisible) { HideNow(); return; }
        View.Live = true;
        var wa = SystemParameters.WorkArea;  // the taskbar is already excluded, wherever it is docked
        View.FitHeight(wa.Height - 40);      // 14 of shadow room and 6 of air on both sides
        Show();
        UpdateLayout();
        Left = wa.Right - ActualWidth - 6; Top = Math.Max(wa.Top + 6, wa.Bottom - ActualHeight - 6);
        Activate();
    }

    public void HideNow() { View.Live = false; Hide(); }
}

/// <summary>Wires everything together. Idle means: no timers, no render loop, no child processes; only the mouse hook and the tray icon exist.</summary>
sealed class PutaranApp : Application
{
    readonly List<string> _early;
    AppModel _model = null!;
    JobCenter _jobs = null!;
    Tray _tray = null!;
    PopoverWindow _popover = null!;
    ControlCenterWindow _cc = null!;
    DonutWindow _donut = null!;
    DragHook _hook = null!;
    Mutex? _mutex;
    public bool TestDonutAtStart { get; init; }
    DispatcherTimer? _testTimer;   // closes a Donut that no drag is holding open (the test Donut, the shortcut's)
    DispatcherTimer? _dropTimer;   // the button came up over the ring: the drop is on its way, close only if none lands
    bool _testing;
    GlobalHotkey _hotkey = null!;
    string _hotkeyKey = "";
    readonly bool _background;  // started by Launch at Login (--background): the tray icon and nothing else

    public PutaranApp(IEnumerable<string> files, Mutex? mutex, bool background) { _early = files.ToList(); _mutex = mutex; _background = background; ShutdownMode = ShutdownMode.OnExplicitShutdown; }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // an error on one screen or in one handler must not take the tray app (and running jobs) down; it is written to logs\error.log and said once
        DispatcherUnhandledException += (_, a) => { UiLog.Error(a.Exception); if (_tray is null) { MessageBox.Show($"PutaranFile gagal dibuka: {a.Exception.Message}\n\nCatatannya ada di {UiLog.ErrorPath}", "PutaranFile", MessageBoxButton.OK, MessageBoxImage.Error); return; }
            a.Handled = true; _tray.Balloon("Ada yang gagal", $"{a.Exception.Message} Catatannya ada di {UiLog.ErrorPath}", true); };
        Resources.MergedDictionaries.Add(AppStyles.Dictionary());
        ProcessRunner.ProtectApp();  // from now on every child process dies with the app, even after a crash
        var env = Env.Real;
        var settings = AppSettings.Load(Runtime.Settings(env), Setup.InstalledProfile(env));
        _jobs = new JobCenter(new RecentStore(Runtime.RecentFile(env)), (job, plan) => Sidecar.Runner(job, plan));
        _model = new AppModel(settings, _jobs);
        try { new SetupRunner().SyncScripts(); } catch (SetupException) { }  // an updated app brings newer Python scripts: refresh the copy (if the engine is installed)
        try { if (OperatingSystem.IsWindows()) { LoginItem.Refresh(new HkcuRegistry(), Environment.ProcessPath!); ExplorerMenu.Refresh(new HkcuRegistry(), Environment.ProcessPath!); } } catch (Exception ex) when (ex is ArgumentException or UnauthorizedAccessException or System.Security.SecurityException) { }  // the app moved (portable copy -> installer): repoint the login item and the right-click menu

        _hotkey = new GlobalHotkey(); _hotkey.Pressed += OpenFromShortcut;
        _model.Changed += SyncHotkey;  // before the windows subscribe, so they already see ShortcutNote
        SyncHotkey();

        _tray = new Tray(Quit);
        _popover = new PopoverWindow(_model);
        _popover.View.Quit = Quit;
        _cc = new ControlCenterWindow(_model);
        _model.OpenControlCenter = ShowControlCenter; _popover.View.OpenControlCenter = ShowControlCenter;
        _tray.TestDonut += TestDonut; _model.TestDonut = TestDonut; _tray.Clicked += _popover.Toggle; _tray.OpenSettings += ShowControlCenter;
        _jobs.Started += j => _tray.Balloon("Mulai", $"{j.Title} · {Path.GetFileName(j.Input.TrimEnd('\\', '/'))}");
        _jobs.Finished += (j, r) => Dispatcher.BeginInvoke(() => _tray.Balloon(r.Ok ? "Selesai" : "Gagal", r.Ok ? $"{r.Label} · {r.Name}" : $"{r.Name}: {r.Detail}", !r.Ok));
        _jobs.Changed += UpdateTray;

        _donut = new DonutWindow();
        _donut.Chosen += (slice, files) =>
        {
            if (_testing) { _tray.Balloon("Uji Tampilan Donut", $"Irisan terpilih: {slice.Title}. (Hanya uji tampilan, tidak ada yang diproses.)"); EndDonut(); return; }
            _model.Choose(slice, files.ToList()); EndDonut();
        };
        _hook = new DragHook(Dispatcher) { Settings = () => _model.Settings };
        _donut.IsVisibleChanged += (_, _) => _hook.DonutVisible = _donut.IsVisible;
        _hook.Begin = (x, y, root) =>
        {
            var files = ExplorerSelection.Get(root);
            if (!_hook.ButtonHeld) return;  // let go while Explorer was answering: nothing is being dragged any more
            _dropTimer?.Stop();
            // Explorer did not say what is selected (tabs, odd shell): the Donut still opens, as a bare ring, and fills from the dragged files' own paths
            if (!_donut.ShowAt(x, y, files, _model.Settings, _model.Access, allowEmpty: true)) return;
            _hook.InstallKeys();
        };
        _hook.End = (x, y) =>
        {
            if (!_donut.IsShown) return;
            if (_model.Settings.DragButton == DragButton.Middle) { _donut.ChooseAt(x, y); EndDonut(); return; }  // a middle-button drag has no drop: the release picks the Slice under the pointer
            if (!_donut.Covers(x, y)) { EndDonut(); return; }
            // Explorer delivers the drop after this event. A Donut that hid itself first would leave the file to the folder underneath, so it waits for Chosen (which closes it) and gives up after a moment.
            if (_dropTimer is null) { _dropTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) }; _dropTimer.Tick += (_, _) => EndDonut(); }
            _dropTimer.Stop(); _dropTimer.Start();
        };
        _hook.Move = (x, y) => _donut.HoverAt(x, y);
        _hook.ButtonDown = p => { if (_donut.IsShown && !_donut.Covers(p.X, p.Y)) EndDonut(); };  // a click outside closes a Donut that no drag holds open
        _hook.Escape = EndDonut; _hook.Flip = () => _donut.FlipSide(); _hook.Wheel = d => _donut.FlipSide(fromWheel: true);
        _hook.Install();

        SingleInstance.Listen(lines => Dispatcher.BeginInvoke(() => Receive(lines)));
        Exit += (_, _) => Cleanup();
        SessionEnding += (_, _) => Cleanup();
        if (TestDonutAtStart) Dispatcher.BeginInvoke(DispatcherPriority.Background, TestDonut);
        var refused = _early.Count > 0 && !_model.Add(_early);
        // a silent start (Launch at Login, --background) and the Explorer menu's start with files are the tray icon and nothing else; only a manual launch shows the Control Center
        var quiet = _background || _early.Count > 0;
        if (refused || LaunchMode.OpensControlCenter(quiet, _model.Settings)) ShowControlCenter();  // first run: its Quick Setup is the whole window
        else if (_model.ShowQuickSetup && !quiet) _popover.Toggle();
    }

    void ShowControlCenter() { _popover.HideNow(); _cc.ShowAndFocus(); }

    void EndDonut() { _testing = false; _testTimer?.Stop(); _dropTimer?.Stop(); _donut.HideNow(); _hook.RemoveKeys(); }

    /// <summary>"Uji Tampilan Donut": an interactive Donut at the cursor for a sample photo, to see the glass without dragging from Explorer. Esc or 20 s closes it.</summary>
    void TestDonut() { _testing = true; if (!OpenAtCursor(new List<string> { SampleImage.Path() }, allowEmpty: true)) _testing = false; }

    /// <summary>The Donut at the cursor without a drag (the test, the shortcut): it stays until a Slice is chosen, Esc, a click outside, or 25 s.</summary>
    bool OpenAtCursor(List<string> files, bool allowEmpty = false)
    {
        Win32.GetCursorPos(out var p);
        if (!_donut.ShowAt(p.X, p.Y, files, _model.Settings, _testing ? RemoveBgAccess.All : _model.Access, allowEmpty)) return false;
        _hook.InstallKeys();
        _testTimer ??= new DispatcherTimer { Interval = TimeSpan.FromSeconds(25) };
        _testTimer.Tick -= TestTimeout; _testTimer.Tick += TestTimeout; _testTimer.Stop(); _testTimer.Start();  // exists only while this Donut is up
        return true;
    }

    /// <summary>The global shortcut: the Donut for what Explorer has selected, no drag.</summary>
    void OpenFromShortcut()
    {
        var root = Win32.GetAncestor(Win32.GetForegroundWindow(), 2);
        if (!DragHook.IsExplorerSurface(root)) { _tray.Balloon("PutaranFile", "Pintasan ini bekerja di jendela File Explorer atau Desktop: pilih file dulu."); return; }
        var files = ExplorerSelection.Get(root);
        if (files.Count == 0) { _tray.Balloon("PutaranFile", "Pilih satu file atau lebih di Explorer dulu."); return; }
        if (_donut.IsShown) EndDonut();
        _testing = false; OpenAtCursor(files);
    }

    void SyncHotkey()
    {
        var s = _model.Settings; var key = s.GlobalShortcutEnabled && !_model.ShortcutRecording ? s.GlobalShortcut : "";
        if (key == _hotkeyKey) return;
        _hotkeyKey = key;
        var ok = _hotkey.Register(key.Length > 0 ? s.GlobalShortcutKeys : null);
        if (key.Length > 0) _model.ShortcutNote = ok ? null : $"{s.GlobalShortcut} sudah dipakai program lain. Pilih kombinasi lain.";
    }
    void TestTimeout(object? s, EventArgs e) => EndDonut();

    void UpdateTray()
    {
        var running = _jobs.Jobs.Where(j => j.State == JobState.Running).ToList();
        _tray.Update(running.Count, running.Count == 0 ? 0 : running.Average(j => j.Pct));
    }

    /// <summary>Files (or a request to show the popover) from a second launch: the Explorer right-click menu.</summary>
    void Receive(List<string> lines)
    {
        if (lines.Contains(SingleInstance.TestDonutToken)) TestDonut();
        if (lines.Contains(SingleInstance.ShowToken)) ShowControlCenter();  // a second manual launch brings the window up
        var files = lines.Where(l => l != SingleInstance.ShowToken && Path.IsPathRooted(l) && File.Exists(l)).Take(200).ToList();
        if (files.Count > 0 && !_model.Add(files)) ShowControlCenter();  // the right-click menu is silent: when a file is refused, the window says why
        if (lines.Contains(SingleInstance.QuitToken)) Quit();
    }

    void Quit() { Shutdown(); }

    void Cleanup()
    {
        if (_cc is not null) _cc.AllowClose = true;
        _hook?.Dispose(); _hotkey?.Dispose();
        _jobs?.CancelAll();
        ProcessRunner.TerminateAll();  // nothing may outlive the app
        _tray?.Dispose();
        try { _mutex?.ReleaseMutex(); } catch (ApplicationException) { }
    }
}
