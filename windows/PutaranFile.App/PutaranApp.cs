using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Effects;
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
        Show();
        UpdateLayout();
        var wa = SystemParameters.WorkArea;  // the taskbar is already excluded, wherever it is docked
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
    readonly bool _background;  // started by Launch at Login (--background): the tray icon and nothing else

    public PutaranApp(IEnumerable<string> files, Mutex? mutex, bool background) { _early = files.ToList(); _mutex = mutex; _background = background; ShutdownMode = ShutdownMode.OnExplicitShutdown; }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        ProcessRunner.ProtectApp();  // from now on every child process dies with the app, even after a crash
        var env = Env.Real;
        var settings = AppSettings.Load(Runtime.Settings(env), Setup.InstalledProfile(env));
        _jobs = new JobCenter(new RecentStore(Runtime.RecentFile(env)), (job, plan) => Sidecar.Runner(job, plan));
        _model = new AppModel(settings, _jobs);
        try { new SetupRunner().SyncScripts(); } catch (SetupException) { }  // an updated app brings newer Python scripts: refresh the copy (if the engine is installed)
        try { if (OperatingSystem.IsWindows()) LoginItem.Refresh(new HkcuRegistry(), Environment.ProcessPath!); } catch (Exception ex) when (ex is ArgumentException or UnauthorizedAccessException or System.Security.SecurityException) { }  // the app moved: repoint the login item

        _tray = new Tray(Quit);
        _popover = new PopoverWindow(_model);
        _popover.View.Quit = Quit;
        _cc = new ControlCenterWindow(_model);
        _model.OpenControlCenter = ShowControlCenter; _popover.View.OpenControlCenter = ShowControlCenter;
        _tray.Clicked += _popover.Toggle; _tray.OpenSettings += ShowControlCenter;
        _jobs.Started += j => _tray.Balloon("Mulai", $"{j.Title} · {Path.GetFileName(j.Input.TrimEnd('\\', '/'))}");
        _jobs.Finished += (j, r) => Dispatcher.BeginInvoke(() => _tray.Balloon(r.Ok ? "Selesai" : "Gagal", r.Ok ? $"{r.Label} · {r.Name}" : $"{r.Name}: {r.Detail}", !r.Ok));
        _jobs.Changed += UpdateTray;

        _donut = new DonutWindow();
        _donut.Chosen += (slice, files) => { _model.Choose(slice, files.ToList()); EndDonut(); };
        _hook = new DragHook(Dispatcher) { DonutVisible = () => _donut.IsShown, Settings = () => _model.Settings };
        _hook.Begin = (x, y, root) =>
        {
            var files = ExplorerSelection.Get(root);
            if (files.Count == 0 || !_donut.ShowAt(x, y, files, _model.Settings)) return;
            _hook.InstallKeys();
        };
        _hook.End = () => Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Background, EndDonut);  // after the drop had its chance to land
        _hook.Escape = EndDonut; _hook.Flip = () => _donut.FlipSide(); _hook.Wheel = d => _donut.FlipSide(fromWheel: true);
        _hook.Install();

        SingleInstance.Listen(lines => Dispatcher.BeginInvoke(() => Receive(lines)));
        Exit += (_, _) => Cleanup();
        SessionEnding += (_, _) => Cleanup();
        if (_early.Count > 0) _model.Add(_early);
        // a silent start (Launch at Login, --background) and the Explorer menu's start with files are the tray icon and nothing else; only a manual launch shows the Control Center
        var quiet = _background || _early.Count > 0;
        if (LaunchMode.OpensControlCenter(quiet, _model.Settings)) ShowControlCenter();  // first run: its Quick Setup is the whole window
        else if (_model.ShowQuickSetup && !quiet) _popover.Toggle();
    }

    void ShowControlCenter() { _popover.HideNow(); _cc.ShowAndFocus(); }

    void EndDonut() { _donut.HideNow(); _hook.RemoveKeys(); }

    void UpdateTray()
    {
        var running = _jobs.Jobs.Where(j => j.State == JobState.Running).ToList();
        _tray.Update(running.Count, running.Count == 0 ? 0 : running.Average(j => j.Pct));
    }

    /// <summary>Files (or a request to show the popover) from a second launch: the Explorer right-click menu.</summary>
    void Receive(List<string> lines)
    {
        if (lines.Contains(SingleInstance.ShowToken)) ShowControlCenter();  // a second manual launch brings the window up
        var files = lines.Where(l => l != SingleInstance.ShowToken && Path.IsPathRooted(l) && File.Exists(l)).Take(200).ToList();
        if (files.Count > 0) _model.Add(files);
    }

    void Quit() { Shutdown(); }

    void Cleanup()
    {
        if (_cc is not null) _cc.AllowClose = true;
        _hook?.Dispose();
        _jobs?.CancelAll();
        ProcessRunner.TerminateAll();  // nothing may outlive the app
        _tray?.Dispose();
        try { _mutex?.ReleaseMutex(); } catch (ApplicationException) { }
    }
}
