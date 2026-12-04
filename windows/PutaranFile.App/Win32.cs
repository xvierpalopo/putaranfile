using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>The few Win32 calls the app needs: a window that never takes focus, a blurred backdrop, the low-level hooks of the Donut trigger.</summary>
static class Win32
{
    public const int GWL_EXSTYLE = -20, WS_EX_NOACTIVATE = 0x08000000, WS_EX_TOOLWINDOW = 0x80, WS_EX_TRANSPARENT = 0x20;
    public const int WH_KEYBOARD_LL = 13, WH_MOUSE_LL = 14, WM_LBUTTONDOWN = 0x201, WM_LBUTTONUP = 0x202, WM_MOUSEMOVE = 0x200, WM_MOUSEWHEEL = 0x20A, WM_KEYDOWN = 0x100, WM_SYSKEYDOWN = 0x104;
    public const int VK_CONTROL = 0x11, VK_SHIFT = 0x10, VK_MENU = 0x12, VK_TAB = 0x09, VK_ESCAPE = 0x1B;
    public static readonly IntPtr HWND_TOPMOST = new(-1);
    public const uint SWP_NOACTIVATE = 0x10, SWP_SHOWWINDOW = 0x40, SWP_NOSIZE = 0x1;

    public delegate IntPtr HookProc(int code, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct MSLLHOOKSTRUCT { public POINT Pt; public int MouseData; public int Flags, Time; public IntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] public struct KBDLLHOOKSTRUCT { public int VkCode, ScanCode, Flags, Time; public IntPtr Extra; }

    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr SetWindowsHookEx(int id, HookProc proc, IntPtr mod, uint thread);
    [DllImport("user32.dll")] public static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] public static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int max);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr GetModuleHandle(string? name);
    [DllImport("user32.dll")] static extern int SetWindowCompositionAttribute(IntPtr h, ref WindowCompositionAttributeData data);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);

    [StructLayout(LayoutKind.Sequential)] struct AccentPolicy { public int State, Flags, GradientColor, AnimationId; }
    [StructLayout(LayoutKind.Sequential)] struct WindowCompositionAttributeData { public int Attribute; public IntPtr Data; public int SizeOfData; }

    public static void MakeNoActivate(Window w)
    {
        var h = new WindowInteropHelper(w).EnsureHandle();
        SetWindowLongPtr(h, GWL_EXSTYLE, (IntPtr)((long)GetWindowLongPtr(h, GWL_EXSTYLE) | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW));
    }

    /// <summary>Best-effort blur behind the window (Acrylic where the OS has it). Never throws: the glass is drawn by WPF too, so a window without blur still looks right.
    /// <paramref name="tintAbgr"/> is 0xAABBGGRR; a tiny alpha keeps the backdrop crystal clear.</summary>
    public static void EnableBlur(Window w, uint tintAbgr)
    {
        try
        {
            var h = new WindowInteropHelper(w).EnsureHandle();
            var accent = new AccentPolicy { State = 4 /* ACRYLICBLURBEHIND; Windows 10 1803+ */, Flags = 2, GradientColor = unchecked((int)tintAbgr) };
            var size = Marshal.SizeOf(accent); var p = Marshal.AllocHGlobal(size);
            try
            {
                Marshal.StructureToPtr(accent, p, false);
                var data = new WindowCompositionAttributeData { Attribute = 19 /* WCA_ACCENT_POLICY */, Data = p, SizeOfData = size };
                SetWindowCompositionAttribute(h, ref data);
            }
            finally { Marshal.FreeHGlobal(p); }
        }
        catch (Exception e) when (e is EntryPointNotFoundException or DllNotFoundException or COMException) { }
    }

    /// <summary>Dark title bar for a dark window (Windows 10 1809+ / 11; attribute 20, 19 on the oldest builds). Best-effort.</summary>
    public static void UseDarkTitleBar(Window w, bool dark)
    {
        try
        {
            var h = new WindowInteropHelper(w).EnsureHandle(); var v = dark ? 1 : 0;
            if (DwmSetWindowAttribute(h, 20, ref v, sizeof(int)) != 0) DwmSetWindowAttribute(h, 19, ref v, sizeof(int));
        }
        catch (Exception e) when (e is EntryPointNotFoundException or DllNotFoundException) { }
    }

    /// <summary>Windows 11: round corners of the popover window.</summary>
    public static void RoundCorners(Window w)
    {
        try { var h = new WindowInteropHelper(w).EnsureHandle(); var v = 2; /* DWMWCP_ROUND */ DwmSetWindowAttribute(h, 33, ref v, sizeof(int)); }
        catch (Exception e) when (e is EntryPointNotFoundException or DllNotFoundException) { }
    }

    public static bool CtrlDown => (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;
    /// <summary>The modifier keys held right now (the drag trigger compares them with the user's choice).</summary>
    public static HeldKeys Held => (CtrlDown ? HeldKeys.Control : 0) | ((GetAsyncKeyState(VK_MENU) & 0x8000) != 0 ? HeldKeys.Alt : 0) | ((GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0 ? HeldKeys.Shift : 0);
    public static string ClassOf(IntPtr h) { var sb = new System.Text.StringBuilder(64); GetClassName(h, sb, sb.Capacity); return sb.ToString(); }
}
