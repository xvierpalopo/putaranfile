using System.Runtime.InteropServices;
using System.Windows.Threading;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>Modifier + drag a file out of Explorer (or the desktop; Ctrl unless the user chose another in Pintasan & Gestur): the Donut appears at the cursor. A low-level mouse hook watches the button; the key hook only exists while the Donut is up
/// (the flip key turns it, Esc cancels). The hook procedures do nothing but note state and queue work: the slow part (asking Explorer for the selection) runs on the UI thread, never inside the hook.</summary>
sealed class DragHook : IDisposable
{
    readonly Dispatcher _ui;
    readonly Win32.HookProc _mouseProc, _keyProc;  // kept in fields: a delegate the GC collects would crash the next mouse move
    IntPtr _mouse, _keys;
    bool _down, _fromExplorer, _begun;
    Win32.POINT _downPt;

    public Func<bool> DonutVisible = () => false;
    public Func<AppSettings> Settings = () => new AppSettings();  // read at every event: a change in the Control Center applies to the next drag
    public Action<int, int, IntPtr>? Begin;   // screen pixel x, y and the Explorer window the drag started in
    public Action? End, Escape, Flip;
    public Action<int>? Wheel;

    public DragHook(Dispatcher ui) { _ui = ui; _mouseProc = MouseProc; _keyProc = KeyProc; }

    public void Install() { if (_mouse == IntPtr.Zero) _mouse = Win32.SetWindowsHookEx(Win32.WH_MOUSE_LL, _mouseProc, Win32.GetModuleHandle(null), 0); }

    /// <summary>Only while the Donut is on screen.</summary>
    public void InstallKeys() { if (_keys == IntPtr.Zero) _keys = Win32.SetWindowsHookEx(Win32.WH_KEYBOARD_LL, _keyProc, Win32.GetModuleHandle(null), 0); }
    public void RemoveKeys() { if (_keys != IntPtr.Zero) { Win32.UnhookWindowsHookEx(_keys); _keys = IntPtr.Zero; } }

    static IntPtr RootAt(Win32.POINT p) { var h = Win32.WindowFromPoint(p); return h == IntPtr.Zero ? IntPtr.Zero : Win32.GetAncestor(h, 2 /* GA_ROOT */); }
    static bool IsExplorerSurface(IntPtr root) => root != IntPtr.Zero && Win32.ClassOf(root) is "CabinetWClass" or "Progman" or "WorkerW";

    IntPtr MouseProc(int code, IntPtr w, IntPtr l)
    {
        if (code >= 0)
        {
            var msg = (int)w;
            if (msg == Win32.WM_MOUSEMOVE && !_down) return Win32.CallNextHookEx(_mouse, code, w, l);  // the common case costs nothing
            var info = Marshal.PtrToStructure<Win32.MSLLHOOKSTRUCT>(l);
            switch (msg)
            {
                case Win32.WM_LBUTTONDOWN: _down = true; _begun = false; _downPt = info.Pt; _fromExplorer = IsExplorerSurface(RootAt(info.Pt)); break;
                case Win32.WM_MOUSEMOVE when _down && !_begun && _fromExplorer && Settings().Triggers(Win32.Held) && Math.Abs(info.Pt.X - _downPt.X) + Math.Abs(info.Pt.Y - _downPt.Y) > 10:
                    _begun = true; var p = info.Pt; var root = RootAt(_downPt);
                    _ui.BeginInvoke(() => Begin?.Invoke(p.X, p.Y, root));
                    break;
                case Win32.WM_LBUTTONUP: { var was = _begun; _down = false; _begun = false; if (was) _ui.BeginInvoke(() => End?.Invoke()); break; }
                case Win32.WM_MOUSEWHEEL when DonutVisible() && Settings().WheelFlips(): var delta = (short)((info.MouseData >> 16) & 0xFFFF); _ui.BeginInvoke(() => Wheel?.Invoke(delta)); break;
            }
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
        RemoveKeys();
        if (_mouse != IntPtr.Zero) { Win32.UnhookWindowsHookEx(_mouse); _mouse = IntPtr.Zero; }
    }
}

/// <summary>What is selected in the Explorer window (or on the desktop) a drag started in. Windows does not tell a drop target what is being dragged until the drop, so this asks the shell.</summary>
static class ExplorerSelection
{
    public static List<string> Get(IntPtr rootHwnd)
    {
        var paths = new List<string>();
        try
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!;
            foreach (dynamic w in shell.Windows())
            {
                try
                {
                    if ((long)w.HWND != (long)rootHwnd) continue;
                    foreach (dynamic item in w.Document.SelectedItems()) paths.Add((string)item.Path);
                    break;
                }
                catch (COMException) { }
                catch (Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { }
            }
            if (paths.Count == 0 && Win32.ClassOf(rootHwnd) is "Progman" or "WorkerW")  // the desktop is not in Windows(): ask for it by id
            {
                object loc = 0, empty = Type.Missing; int hwnd;
                dynamic desk = shell.Windows().FindWindowSW(ref loc, ref empty, 8 /* SWC_DESKTOP */, out hwnd, 1 /* SWFO_NEEDDISPATCH */);
                foreach (dynamic item in desk.Document.SelectedItems()) paths.Add((string)item.Path);
            }
        }
        catch (Exception e) when (e is COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException or ArgumentNullException or InvalidCastException or NotSupportedException) { }
        return paths.Where(p => File.Exists(p) || Directory.Exists(p)).Take(200).ToList();
    }
}
