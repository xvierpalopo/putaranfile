using System.Runtime.InteropServices;
using System.Windows.Interop;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>The global shortcut: one RegisterHotKey on a hidden message-only window. The system delivers WM_HOTKEY; nothing polls and no keyboard hook is needed.</summary>
sealed class GlobalHotkey : IDisposable
{
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    const int Id = 0x5046, WM_HOTKEY = 0x0312;

    readonly HwndSource _src;
    bool _on;
    public event Action? Pressed;

    public GlobalHotkey()
    {
        _src = new HwndSource(new HwndSourceParameters("PutaranFile.Hotkey") { ParentWindow = new IntPtr(-3) /* HWND_MESSAGE */, Width = 0, Height = 0, WindowStyle = 0 });
        _src.AddHook(Hook);
    }

    IntPtr Hook(IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled)
    {
        if (msg == WM_HOTKEY && (int)w == Id) { handled = true; Pressed?.Invoke(); }
        return IntPtr.Zero;
    }

    /// <summary>Registers <paramref name="sc"/> (null = just unregister). False = another program owns that combination.</summary>
    public bool Register(Shortcut? sc)
    {
        if (_on) { UnregisterHotKey(_src.Handle, Id); _on = false; }
        if (sc is not { } s) return true;
        _on = RegisterHotKey(_src.Handle, Id, s.Win32Modifiers, (uint)s.Vk);
        return _on;
    }

    public void Dispose() { Register(null); _src.Dispose(); }
}
