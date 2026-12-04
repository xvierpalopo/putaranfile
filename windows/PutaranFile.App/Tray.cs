using System.Runtime.InteropServices;
using PutaranFile.Core;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

namespace PutaranFile.App;

/// <summary>The ⊚ in the notification area: a ring that fills with the progress of the running Jobs, left click opens the popover, balloon notifications (Windows shows them as toasts)
/// when a Job starts and ends. Redrawn only when something changed.</summary>
sealed class Tray : IDisposable
{
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);

    readonly Forms.NotifyIcon _icon;
    int _lastKey = -2;
    public event Action? Clicked, OpenSettings, TestDonut;

    public Tray(Action quit)
    {
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Buka PutaranFile", null, (_, _) => Clicked?.Invoke());
        menu.Items.Add("Buka Pengaturan Lengkap…", null, (_, _) => OpenSettings?.Invoke());
        menu.Items.Add("Uji Tampilan Donut", null, (_, _) => TestDonut?.Invoke());
        menu.Items.Add("Keluar", null, (_, _) => quit());
        _icon = new Forms.NotifyIcon { Text = "PutaranFile", Visible = true, ContextMenuStrip = menu };
        _icon.MouseUp += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Clicked?.Invoke(); };
        Update(0, 0);
    }

    static Drawing.Image? _logo; static bool _logoTried;
    static Drawing.Image? Logo()
    {
        if (_logoTried) return _logo; _logoTried = true;
        try { using var s = typeof(Tray).Assembly.GetManifestResourceStream("logo.png"); if (s is not null) { using var tmp = Drawing.Image.FromStream(s); _logo = new Drawing.Bitmap(tmp); } }
        catch (Exception e) when (e is ArgumentException or IOException or ExternalException) { }
        return _logo;
    }

    static bool TaskbarLight()
    {
        try { return Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0) is 1; }
        catch (Exception e) when (e is System.Security.SecurityException or IOException) { return false; }
    }

    /// <summary>Idle: an outline ring with a dot (⊚). Running: the ring is drawn as a progress arc, with the dot kept.</summary>
    public void Update(int active, double pct)
    {
        var key = active == 0 ? -1 : (int)(pct / 5);
        if (key == _lastKey) return;
        _lastKey = key;
        var fg = TaskbarLight() ? Drawing.Color.FromArgb(32, 32, 32) : Drawing.Color.White;
        var px = Math.Max(Forms.SystemInformation.SmallIconSize.Width, 16);  // 16 at 100 %, 24 at 150 %
        using var bmp = new Drawing.Bitmap(px, px);
        using (var g = Drawing.Graphics.FromImage(bmp))
        {
            g.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias; g.InterpolationMode = Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = Drawing.Drawing2D.PixelOffsetMode.HighQuality;
            if (Logo() is { } logo) g.DrawImage(logo, 0, 0, px, px);
            else
            {   // no logo asset: the old ring with a dot
                var k = px / 32f;
                using var track = new Drawing.Pen(Drawing.Color.FromArgb(255, fg), 3f * k); g.DrawEllipse(track, 4 * k, 4 * k, 24 * k, 24 * k);
                using var dot = new Drawing.SolidBrush(fg); g.FillEllipse(dot, 12 * k, 12 * k, 8 * k, 8 * k);
            }
            if (active > 0)
            {   // progress: a bold arc around the logo, on a dark halo so it reads on any taskbar
                var w = Math.Max(2.2f * px / 16f, 2.2f); var r = new Drawing.RectangleF(w / 2, w / 2, px - w, px - w); var sweep = (float)Math.Max(pct * 3.6, 14);
                using var halo = new Drawing.Pen(Drawing.Color.FromArgb(200, 0, 0, 0), w + 1.6f) { StartCap = Drawing.Drawing2D.LineCap.Round, EndCap = Drawing.Drawing2D.LineCap.Round };
                using var arc = new Drawing.Pen(Drawing.Color.White, w) { StartCap = Drawing.Drawing2D.LineCap.Round, EndCap = Drawing.Drawing2D.LineCap.Round };
                g.DrawArc(halo, r, -90, sweep); g.DrawArc(arc, r, -90, sweep);
            }
        }
        var h = bmp.GetHicon();
        try { using var tmp = Drawing.Icon.FromHandle(h); var old = _icon.Icon; _icon.Icon = (Drawing.Icon)tmp.Clone(); old?.Dispose(); }
        finally { DestroyIcon(h); }  // GetHicon hands over a GDI handle that nothing else frees
        _icon.Text = active == 0 ? "PutaranFile" : $"PutaranFile · {active} berjalan · {(int)pct}%";
    }

    public void Balloon(string title, string text, bool error = false)
    {
        _icon.BalloonTipTitle = title; _icon.BalloonTipText = text.Length > 220 ? text[..220] + "…" : text;
        _icon.BalloonTipIcon = error ? Forms.ToolTipIcon.Warning : Forms.ToolTipIcon.Info;
        _icon.ShowBalloonTip(4000);
    }

    public void Dispose() { _icon.Visible = false; _icon.Icon?.Dispose(); _icon.Dispose(); }
}
