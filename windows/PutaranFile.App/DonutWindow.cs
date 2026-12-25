using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>The window around the <see cref="DonutView"/>: borderless, per-pixel transparent, topmost, never activated (it must not steal focus from Explorer mid-drag).
/// No Win32 acrylic and no window region (both fight a layered window and gave a solid white box): the frosted glass is the desktop behind the ring, captured once when the Donut opens,
/// blurred and clipped to the ring by WPF. Hidden = nothing runs: no animation, no timer.</summary>
sealed class DonutWindow : Window
{
    public DonutView View { get; } = new();
    readonly Viewbox _box = new() { Stretch = Stretch.Uniform };
    public event Action<Slice, IReadOnlyList<string>>? Chosen;
    IReadOnlyList<string> _files = Array.Empty<string>();
    AppSettings _settings = new();
    RemoveBgAccess _access = RemoveBgAccess.All;
    int _ox, _oy; double _scale = 1;  // where the ring is on screen: window origin in pixels, pixels per ring unit
    DateTime _lastFlip = DateTime.MinValue;

    public DonutWindow()
    {
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false; ShowActivated = false;
        ResizeMode = ResizeMode.NoResize; Width = Height = DonutView.Size; _box.Child = View; Content = _box; AllowDrop = true;  // the Viewbox scales the ring for Kecil / Besar
        UseLayoutRounding = true;
        View.Chosen += (s, dropped) => Chosen?.Invoke(s, dropped is { Length: > 0 } ? dropped : _files);  // what was really dropped wins over what Explorer said was selected
        SourceInitialized += (_, _) => Win32.MakeNoActivate(this);
        // The drop itself is the source of truth: the moment a file is dragged over the Donut its paths are read, and the faces are rebuilt if Explorer's lookup had missed (or been wrong).
        PreviewDragEnter += OnDrag; PreviewDragOver += OnDrag;
        Drop += (_, e) => { e.Effects = DragDropEffects.None; e.Handled = true; };  // reached only when no Slice took it (the caption): nothing was accepted
    }

    void OnDrag(object sender, DragEventArgs e)
    {
        e.Effects = DragDropEffects.Copy;
        if (e.Data.GetData(DataFormats.FileDrop) is not string[] { Length: > 0 } dropped) return;
        var d = dropped.Take(200).ToList();
        if (d.SequenceEqual(_files, StringComparer.OrdinalIgnoreCase) && View.HasSlices) return;
        UiLog.Write($"drag: FileDrop has {d.Count} file(s), Explorer lookup had {_files.Count}; rebuilding faces");
        _files = d;
        View.Load(d, _settings, _access);
        UiLog.Write($"drag: slices side A={View.SliceCount}");
    }

    public bool IsShown => IsVisible;

    /// <summary>Shows the Donut centred on a physical screen pixel. False = nothing to offer for these files (unless <paramref name="allowEmpty"/>: then a bare ring waits for the drop).</summary>
    public bool ShowAt(int screenX, int screenY, IReadOnlyList<string> files, AppSettings s, RemoveBgAccess access, bool allowEmpty = false)
    {
        _files = files; _settings = s; _access = access;
        var loaded = files.Count > 0 && View.Load(files, s, access);
        if (!loaded)
        {
            if (!allowEmpty) return false;
            View.LoadSlices(new(), new(), "Lepas file di sini", s);
        }
        var hwnd = new WindowInteropHelper(this).EnsureHandle();
        var k = s.DonutSize.Scale();
        var dpi = Win32.DpiAt(screenX, screenY);   // the monitor under the cursor, not the one the window last lived on
        var scale = dpi / 96.0 * k;                // physical pixels per ring unit
        int px = (int)Math.Round(DonutView.Size * scale);
        int x = screenX - (int)Math.Round(DonutView.CenterX * scale), y = screenY - (int)Math.Round(DonutView.CenterY * scale);
        _ox = x; _oy = y; _scale = scale;
        View.SetBackdrop(Capture(x, y, px));
        UiLog.Write($"show: cursor=({screenX},{screenY}) dpi={dpi} size={s.DonutSize} px={px} files={files.Count} slicesA={View.SliceCount} glass={(s.GlassClarity)} theme={(Theme.Light ? "light" : "dark")}");
        Width = Height = DonutView.Size * k;
        if (!IsVisible) Show();
        Win32.SetWindowPos(hwnd, Win32.HWND_TOPMOST, x, y, px, px, Win32.SWP_NOACTIVATE | Win32.SWP_SHOWWINDOW);
        View.Appear();
        return true;
    }

    /// <summary>The desktop under the window as it is right now (the Donut is hidden, so it is not in the picture). Once per opening: nothing is captured while idle.</summary>
    static BitmapSource? Capture(int x, int y, int px)
    {
        try
        {
            using var bmp = new System.Drawing.Bitmap(px, px, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
            using (var g = System.Drawing.Graphics.FromImage(bmp)) g.CopyFromScreen(x, y, 0, 0, new System.Drawing.Size(px, px), System.Drawing.CopyPixelOperation.SourceCopy);
            var data = bmp.LockBits(new System.Drawing.Rectangle(0, 0, px, px), System.Drawing.Imaging.ImageLockMode.ReadOnly, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
            try
            {
                var src = BitmapSource.Create(px, px, 96, 96, PixelFormats.Pbgra32, null, data.Scan0, data.Stride * px, data.Stride);
                src.Freeze(); return src;
            }
            finally { bmp.UnlockBits(data); }
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or ArgumentException or InvalidOperationException or OutOfMemoryException or System.Runtime.InteropServices.ExternalException)
        { UiLog.Write("capture failed: " + e.Message); return null; }
    }

    Point ToRing(int sx, int sy) => new((sx - _ox) / _scale, (sy - _oy) / _scale);
    public bool Covers(int sx, int sy) => IsVisible && View.Covers(ToRing(sx, sy));
    public void HoverAt(int sx, int sy) { if (IsVisible) View.HoverAt(ToRing(sx, sy)); }
    /// <summary>A button was released over the Donut (middle-button drags have no drop): pick the Slice under the pointer. False = none there.</summary>
    public bool ChooseAt(int sx, int sy)
    {
        var hit = View.SliceAt(ToRing(sx, sy));
        if (!IsVisible || hit is not { } s) return false;
        Chosen?.Invoke(s, _files); return true;
    }

    public void HideNow() { if (IsVisible) { Hide(); View.SetBackdrop(null); UiLog.Write("hide"); } }

    /// <summary>Tab, or one flip per 0.4 s from the scroll wheel (trackpad momentum arrives in bursts).</summary>
    public void FlipSide(bool fromWheel = false)
    {
        if (!IsVisible) return;
        if (fromWheel && DateTime.UtcNow - _lastFlip < TimeSpan.FromMilliseconds(400)) return;
        _lastFlip = DateTime.UtcNow; View.Flip();
        UiLog.Write("flip");
    }
}
