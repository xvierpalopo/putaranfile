using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>The window around the <see cref="DonutView"/>: borderless, transparent, topmost, never activated (it must not steal focus from Explorer mid-drag), clipped to the ring so a blurred backdrop
/// only sits where there is glass. When it is hidden nothing runs: no animation, no timer.</summary>
sealed class DonutWindow : Window
{
    [DllImport("gdi32.dll")] static extern IntPtr CreateEllipticRgn(int l, int t, int r, int b);
    [DllImport("gdi32.dll")] static extern IntPtr CreateRoundRectRgn(int l, int t, int r, int b, int w, int h);
    [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr dst, IntPtr a, IntPtr b, int mode);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("user32.dll")] static extern int SetWindowRgn(IntPtr h, IntPtr rgn, bool redraw);

    public DonutView View { get; } = new();
    readonly Viewbox _box = new() { Stretch = Stretch.Uniform };
    public event Action<Slice, IReadOnlyList<string>>? Chosen;
    IReadOnlyList<string> _files = Array.Empty<string>();
    DateTime _lastFlip = DateTime.MinValue;

    public DonutWindow()
    {
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false; ShowActivated = false;
        ResizeMode = ResizeMode.NoResize; Width = Height = DonutView.Size; _box.Child = View; Content = _box; AllowDrop = true;  // the Viewbox scales the ring for Kecil / Besar
        View.Chosen += (s, dropped) => Chosen?.Invoke(s, dropped is { Length: > 0 } ? dropped : _files);  // what was really dropped wins over what Explorer said was selected
        SourceInitialized += (_, _) => { Win32.MakeNoActivate(this); if (Environment.GetEnvironmentVariable("PUTARANFILE_NOBLUR") != "1") Win32.EnableBlur(this, 0x08FFFFFF); };
    }

    public bool IsShown => IsVisible;

    /// <summary>Shows the Donut centred on a screen pixel position. False = nothing to offer for these files.</summary>
    public bool ShowAt(int screenX, int screenY, IReadOnlyList<string> files, AppSettings s)
    {
        _files = files;
        if (!View.Load(files, s)) return false;
        var hwnd = new WindowInteropHelper(this).EnsureHandle();
        var k = s.DonutSize.Scale();
        Width = Height = DonutView.Size * k;
        var scale = Math.Max(Win32.GetDpiForWindow(hwnd), 96u) / 96.0 * k;  // pixels per ring unit: DPI times the size setting
        int px = (int)Math.Round(DonutView.Size * scale);
        if (Environment.GetEnvironmentVariable("PUTARANFILE_NOBLUR") != "1") Win32.EnableBlur(this, Tint(s));
        // the ring's centre, not the window's, sits under the cursor
        int x = screenX - (int)Math.Round(DonutView.CenterX * scale), y = screenY - (int)Math.Round(DonutView.CenterY * scale);
        if (!IsVisible) Show();
        Win32.SetWindowPos(hwnd, Win32.HWND_TOPMOST, x, y, px, px, Win32.SWP_NOACTIVATE | Win32.SWP_SHOWWINDOW);
        ApplyRegion(hwnd, scale);
        View.Appear();
        return true;
    }

    /// <summary>Backdrop tint 0xAABBGGRR: nearly nothing for Bening; a visible but still see-through ground for Seimbang.</summary>
    static uint Tint(AppSettings s) => s.GlassClarity == GlassClarity.Bening ? 0x08FFFFFFu : Theme.Light ? 0x50FFFFFFu : 0x60101018u;

    void ApplyRegion(IntPtr hwnd, double scale)
    {
        try
        {
            var info = View.RegionInfo();
            int S(double v) => (int)Math.Round(v * scale);
            var outer = CreateEllipticRgn(S(DonutView.CenterX - info.Outer), S(DonutView.CenterY - info.Outer), S(DonutView.CenterX + info.Outer), S(DonutView.CenterY + info.Outer));
            var inner = CreateEllipticRgn(S(DonutView.CenterX - info.Inner), S(DonutView.CenterY - info.Inner), S(DonutView.CenterX + info.Inner), S(DonutView.CenterY + info.Inner));
            CombineRgn(outer, outer, inner, 4 /* RGN_DIFF: the hole stays clean and click-through */);
            var pill = CreateRoundRectRgn(S(info.CaptionX), S(info.CaptionY), S(info.CaptionX + info.CaptionW), S(info.CaptionY + info.CaptionH), S(24), S(24));
            CombineRgn(outer, outer, pill, 2 /* RGN_OR */);
            DeleteObject(inner); DeleteObject(pill);
            SetWindowRgn(hwnd, outer, true);  // the system owns the region now
        }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException) { }
    }

    public void HideNow() { if (IsVisible) Hide(); }

    /// <summary>Tab, or one flip per 0.4 s from the scroll wheel (trackpad momentum arrives in bursts).</summary>
    public void FlipSide(bool fromWheel = false)
    {
        if (!IsVisible) return;
        if (fromWheel && DateTime.UtcNow - _lastFlip < TimeSpan.FromMilliseconds(400)) return;
        _lastFlip = DateTime.UtcNow; View.Flip();
    }
}
