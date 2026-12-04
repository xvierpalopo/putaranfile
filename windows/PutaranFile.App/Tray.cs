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
    public event Action? Clicked, OpenSettings;

    public Tray(Action quit)
    {
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Buka PutaranFile", null, (_, _) => Clicked?.Invoke());
        menu.Items.Add("Buka Pengaturan Lengkap…", null, (_, _) => OpenSettings?.Invoke());
        menu.Items.Add("Keluar", null, (_, _) => quit());
        _icon = new Forms.NotifyIcon { Text = "PutaranFile", Visible = true, ContextMenuStrip = menu };
        _icon.MouseUp += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Clicked?.Invoke(); };
        Update(0, 0);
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
        using var bmp = new Drawing.Bitmap(32, 32);
        using (var g = Drawing.Graphics.FromImage(bmp))
        {
            g.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias;
            using var track = new Drawing.Pen(Drawing.Color.FromArgb(active == 0 ? 255 : 90, fg), 3f);
            g.DrawEllipse(track, 4, 4, 24, 24);
            if (active > 0) { using var arc = new Drawing.Pen(Drawing.Color.FromArgb(10, 132, 255), 3.6f) { StartCap = Drawing.Drawing2D.LineCap.Round, EndCap = Drawing.Drawing2D.LineCap.Round }; g.DrawArc(arc, 4, 4, 24, 24, -90, (float)Math.Max(pct * 3.6, 12)); }
            using var dot = new Drawing.SolidBrush(fg);
            g.FillEllipse(dot, 12, 12, 8, 8);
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
