using System.Runtime.InteropServices;
using System.Windows.Threading;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>Modifier + drag a file out of Explorer (or the desktop; Shift unless the user chose another in Pintasan & Gestur): the Donut appears at the cursor. A low-level mouse hook watches the button; the key hook only exists while the Donut is up
/// (the flip key turns it, Esc cancels). The hooks live on their own thread: Windows waits for a low-level hook on every mouse move and silently drops one that answers too late, so a busy UI thread must not be the one
/// answering. The hook procedures only note state (this thread alone touches it) and queue work for the UI thread, where the slow part (asking Explorer for the selection) runs.</summary>
sealed class DragHook : IDisposable
{
    readonly Dispatcher _ui;
    Dispatcher? _pump;   // the hook thread's message loop
    readonly Win32.HookProc _mouseProc, _keyProc;  // kept in fields: a delegate the GC collects would crash the next mouse move
    IntPtr _mouse, _keys;
    volatile bool _down;
    bool _fromExplorer, _begun, _armed;
    Win32.POINT _downPt, _anchor;
    DateTime _anchorAt;
    IntPtr _holdRoot;
    DispatcherTimer? _hold;   // exists only while a drag waits for Hold-to-Open; stopped at the button release
    volatile bool _movePending; Win32.POINT _lastMove;

    /// <summary>Told by the app: the hook thread may not ask a window.</summary>
    public volatile bool DonutVisible;
    /// <summary>Is the drag button down right now? (It can come up while Explorer is still being asked for the selection.)</summary>
    public bool ButtonHeld => _down;
    public Func<AppSettings> Settings = () => new AppSettings();  // read at every event: a change in the Control Center applies to the next drag
    public Action<int, int, IntPtr>? Begin;   // screen pixel x, y and the Explorer window the drag started in
    public Action<int, int>? End;             // the drag button was released at this pixel
    public Action? Escape, Flip;
    public Action<int>? Wheel;
    public Action<int, int>? Move;            // the pointer, while the Donut is up (the Donut hovers by it: a middle-button drag delivers no OLE events)
    public Action<Win32.POINT>? ButtonDown;   // a mouse button went down while the Donut is up (a click outside closes the one opened by the shortcut)

    public DragHook(Dispatcher ui) { _ui = ui; _mouseProc = MouseProc; _keyProc = KeyProc; }

    public void Install()
    {
        if (_pump is not null) return;
        using var ready = new ManualResetEventSlim();
        var t = new Thread(() =>
        {
            _pump = Dispatcher.CurrentDispatcher;
            _mouse = Win32.SetWindowsHookEx(Win32.WH_MOUSE_LL, _mouseProc, Win32.GetModuleHandle(null), 0);
            if (_mouse == IntPtr.Zero) UiLog.Write("mouse hook refused: " + Marshal.GetLastWin32Error());
            ready.Set();
            Dispatcher.Run();
        }) { IsBackground = true, Name = "PutaranFile.hooks", Priority = ThreadPriority.AboveNormal };
        t.SetApartmentState(ApartmentState.STA);
        t.Start(); ready.Wait();
    }

    /// <summary>Only while the Donut is on screen.</summary>
    public void InstallKeys() => _pump?.BeginInvoke(() => { if (_keys == IntPtr.Zero) _keys = Win32.SetWindowsHookEx(Win32.WH_KEYBOARD_LL, _keyProc, Win32.GetModuleHandle(null), 0); });
    public void RemoveKeys() => _pump?.BeginInvoke(Unkey);
    void Unkey() { if (_keys != IntPtr.Zero) { Win32.UnhookWindowsHookEx(_keys); _keys = IntPtr.Zero; } }

    static IntPtr RootAt(Win32.POINT p) { var h = Win32.WindowFromPoint(p); return h == IntPtr.Zero ? IntPtr.Zero : Win32.GetAncestor(h, 2 /* GA_ROOT */); }
    public static bool IsExplorerSurface(IntPtr root) => root != IntPtr.Zero && Win32.ClassOf(root) is "CabinetWClass" or "Progman" or "WorkerW";

    void StopHold() { _hold?.Stop(); _armed = false; }

    /// <summary>The drag has started but no modifier opened the Donut: if the pointer then stays put for the configured time, open it. A 40 ms timer, alive only during this one drag.</summary>
    void StartHold(Win32.POINT p, IntPtr root)
    {
        _armed = true; _anchor = p; _anchorAt = DateTime.UtcNow; _holdRoot = root;
        _hold ??= new DispatcherTimer(DispatcherPriority.Input, _pump!) { Interval = TimeSpan.FromMilliseconds(40) };
        _hold.Tick -= HoldTick; _hold.Tick += HoldTick; _hold.Start();
    }

    void HoldTick(object? sender, EventArgs e)
    {
        if (!_down || _begun) { StopHold(); return; }
        Win32.GetCursorPos(out var p);
        if (Math.Abs(p.X - _anchor.X) > Prefs.HoldTolerance || Math.Abs(p.Y - _anchor.Y) > Prefs.HoldTolerance) { _anchor = p; _anchorAt = DateTime.UtcNow; return; }  // still moving: the pause starts over
        if (!Settings().HoldElapsed((DateTime.UtcNow - _anchorAt).TotalMilliseconds)) return;
        StopHold(); _begun = true;
        var root = _holdRoot; _ui.BeginInvoke(() => Begin?.Invoke(p.X, p.Y, root));
    }

    IntPtr MouseProc(int code, IntPtr w, IntPtr l)
    {
        if (code >= 0)
        {
            var msg = (int)w;
            if (msg == Win32.WM_MOUSEMOVE && !_down && !DonutVisible) return Win32.CallNextHookEx(_mouse, code, w, l);  // the common case costs nothing
            var s = Settings();
            var (downMsg, upMsg) = s.DragButton switch { DragButton.Middle => (Win32.WM_MBUTTONDOWN, Win32.WM_MBUTTONUP), DragButton.Right => (Win32.WM_RBUTTONDOWN, Win32.WM_RBUTTONUP), _ => (Win32.WM_LBUTTONDOWN, Win32.WM_LBUTTONUP) };
            var info = Marshal.PtrToStructure<Win32.MSLLHOOKSTRUCT>(l);
            if (msg == Win32.WM_MOUSEMOVE)
            {
                if (_down && !_begun && !_armed && _fromExplorer && s.DragDistanceReached(info.Pt.X - _downPt.X, info.Pt.Y - _downPt.Y))
                {
                    if (s.Triggers(Win32.Held)) { _begun = true; var p = info.Pt; var root = RootAt(_downPt); _ui.BeginInvoke(() => Begin?.Invoke(p.X, p.Y, root)); }
                    else if (s.HoldOpens()) StartHold(info.Pt, RootAt(_downPt));
                }
                else if (_begun || DonutVisible) { _lastMove = info.Pt; if (!_movePending) { _movePending = true; _ui.BeginInvoke(() => { _movePending = false; Move?.Invoke(_lastMove.X, _lastMove.Y); }); } }  // coalesced: one callback per UI turn
            }
            else if (msg == downMsg) { _down = true; _begun = false; StopHold(); _downPt = info.Pt; _fromExplorer = IsExplorerSurface(RootAt(info.Pt)); if (DonutVisible) { var p = info.Pt; _ui.BeginInvoke(() => ButtonDown?.Invoke(p)); } }
            else if (msg == upMsg) { var was = _begun; _down = false; _begun = false; StopHold(); if (was) { var p = info.Pt; _ui.BeginInvoke(() => End?.Invoke(p.X, p.Y)); } }
            else if ((msg is Win32.WM_LBUTTONDOWN or Win32.WM_MBUTTONDOWN or Win32.WM_RBUTTONDOWN) && DonutVisible) { var p = info.Pt; _ui.BeginInvoke(() => ButtonDown?.Invoke(p)); }
            else if (msg == Win32.WM_MOUSEWHEEL && DonutVisible && s.WheelFlips()) { var delta = (short)((info.MouseData >> 16) & 0xFFFF); _ui.BeginInvoke(() => Wheel?.Invoke(delta)); }
        }
        return Win32.CallNextHookEx(_mouse, code, w, l);
    }

    IntPtr KeyProc(int code, IntPtr w, IntPtr l)
    {
        if (code >= 0 && ((int)w == Win32.WM_KEYDOWN || (int)w == Win32.WM_SYSKEYDOWN))
        {
            var vk = Marshal.PtrToStructure<Win32.KBDLLHOOKSTRUCT>(l).VkCode;
            switch (Settings().KeyAction(vk))
            {
                case GestureKey.Flip: _ui.BeginInvoke(() => Flip?.Invoke()); return (IntPtr)1;  // swallowed: Explorer must not move its focus mid-drag
                case GestureKey.Cancel: _ui.BeginInvoke(() => Escape?.Invoke()); break;  // not swallowed: it also cancels the drag itself
                // anything else, Tab included when it is not the flip key, passes through: Alt+Tab keeps switching windows
            }
        }
        return Win32.CallNextHookEx(_keys, code, w, l);
    }

    public void Dispose()
    {
        if (_pump is not { HasShutdownStarted: false } p) return;
        p.Invoke(() => { StopHold(); Unkey(); if (_mouse != IntPtr.Zero) { Win32.UnhookWindowsHookEx(_mouse); _mouse = IntPtr.Zero; } });  // on the thread that owns them
        p.InvokeShutdown();
    }
}

/// <summary>What is selected in the Explorer window (or on the desktop) a drag started in. Windows does not tell a drop target what is being dragged until the drop, so this asks the shell.
/// Windows 11 Explorer has tabs: every tab reports the same top-level HWND, so the tab is picked by its own window (IShellBrowser.GetWindow = the visible ShellTabWindowClass).</summary>
static class ExplorerSelection
{
    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IServiceProvider { [PreserveSig] int QueryService(ref Guid service, ref Guid riid, [MarshalAs(UnmanagedType.IUnknown)] out object obj); }

    [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellBrowser { [PreserveSig] int GetWindow(out IntPtr hwnd); [PreserveSig] int ContextSensitiveHelp(bool enter); }

    static IntPtr TabHwndOf(object window)
    {
        try
        {
            var sid = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837"); var iid = new Guid("000214E2-0000-0000-C000-000000000046");  // SID_STopLevelBrowser, IID_IShellBrowser
            if (((IServiceProvider)window).QueryService(ref sid, ref iid, out var sb) == 0 && ((IShellBrowser)sb).GetWindow(out var h) == 0) return h;
        }
        catch (Exception e) when (e is COMException or InvalidCastException) { }
        return IntPtr.Zero;
    }

    static List<string> SelectedOf(dynamic doc)
    {
        var l = new List<string>();
        try { foreach (dynamic item in doc.SelectedItems()) l.Add((string)item.Path); }
        catch (COMException) { }
        catch (Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { }
        return l;
    }

    public static List<string> Get(IntPtr rootHwnd)
    {
        var paths = new List<string>(); int windows = 0, same = 0;
        try
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!;
            // the active tab: the one ShellTabWindowClass under the window that is visible
            IntPtr activeTab = IntPtr.Zero;
            for (var t = Win32.FindWindowEx(rootHwnd, IntPtr.Zero, "ShellTabWindowClass", null); t != IntPtr.Zero; t = Win32.FindWindowEx(rootHwnd, t, "ShellTabWindowClass", null))
                if (Win32.IsWindowVisible(t)) { activeTab = t; break; }
            var candidates = new List<List<string>>();
            foreach (dynamic w in shell.Windows())
            {
                windows++;
                try
                {
                    if ((long)w.HWND != (long)rootHwnd) continue;
                    same++;
                    var sel = SelectedOf(w.Document);
                    var tab = TabHwndOf((object)w);
                    if (activeTab != IntPtr.Zero && tab == activeTab) { paths = sel; candidates.Clear(); break; }
                    if (sel.Count > 0) candidates.Add(sel);
                }
                catch (COMException) { }
                catch (Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { }
            }
            if (paths.Count == 0 && candidates.Count > 0) paths = candidates[0];  // tab could not be told apart: the first tab that has a selection
            if (paths.Count == 0 && Win32.ClassOf(rootHwnd) is "Progman" or "WorkerW")  // the desktop is not in Windows(): ask for it by id
            {
                object loc = 0, empty = Type.Missing; int hwnd;
                dynamic desk = shell.Windows().FindWindowSW(ref loc, ref empty, 8 /* SWC_DESKTOP */, out hwnd, 1 /* SWFO_NEEDDISPATCH */);
                paths = SelectedOf(desk.Document);
            }
        }
        catch (Exception e) when (e is COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException or ArgumentNullException or InvalidCastException or NotSupportedException) { UiLog.Write("explorer lookup failed: " + e.Message); }
        var result = paths.Where(p => File.Exists(p) || Directory.Exists(p)).Take(200).ToList();
        UiLog.Write($"explorer: root={Win32.ClassOf(rootHwnd)} 0x{(long)rootHwnd:X} shellWindows={windows} sameRoot={same} files={result.Count}");
        return result;
    }
}
