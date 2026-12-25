using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Animation;
using PutaranFile.Core;
using Shapes = System.Windows.Shapes;

namespace PutaranFile.App;

/// <summary>The Beranda page: a drop zone that reacts to a dragged file, three live status cards, the running queue and the history (or three steps when there is none yet).</summary>
sealed partial class ControlCenterView
{
    void Home(Panel into)
    {
        _pages.SetupAndNotices(into);
        into.Children.Add(Hero());
        if (_m.Pending.Count > 0) into.Children.Add(_pages.Chips());  // the files just dropped: their actions, right here
        if (_m.Notice is { } n) into.Children.Add(Ui.Text(n, 11.5, Theme.Warn, wrap: true).Pad(0, 0, 0, 12));
        into.Children.Add(Strip());

        var jobs = _m.Jobs.Jobs; var recent = _m.Jobs.Recent;
        if (jobs.Count > 0)
        {
            var running = jobs.Count(j => j.State == JobState.Running);
            var list = new StackPanel();
            for (var i = 0; i < jobs.Count; i++) { list.Children.Add(JobCard(jobs[i])); if (i < jobs.Count - 1) list.Children.Add(Divider()); }
            into.Children.Add(Ui.Text(running > 0 ? $"Sedang berjalan · {running} aktif, {jobs.Count - running} antre" : "Antrean", 12, Theme.Dim, FontWeights.SemiBold).Pad(2, 4, 0, 8));
            into.Children.Add(Ui.Card(list));
        }
        if (recent.Count > 0)
        {
            var list = new StackPanel(); var shown = recent.Take(8).ToList();
            for (var i = 0; i < shown.Count; i++) { list.Children.Add(HistoryRow(shown[i])); if (i < shown.Count - 1) list.Children.Add(Divider()); }
            into.Children.Add(Ui.Text("Riwayat konversi", 12, Theme.Dim, FontWeights.SemiBold).Pad(2, 4, 0, 8));
            into.Children.Add(Ui.Card(list, new Thickness(16, 6, 16, 6)));
        }
        else if (jobs.Count == 0) into.Children.Add(Steps());
    }

    static UIElement Divider() => new Shapes.Rectangle { Height = 1, Fill = Theme.Line, Margin = new Thickness(0, 2, 0, 2) };

    // ---- the drop zone

    UIElement Hero()
    {
        var accent = ((SolidColorBrush)Theme.Accent).Color;
        var rest = new Shapes.Rectangle { RadiusX = 18, RadiusY = 18, StrokeDashArray = new DoubleCollection { 5, 4 }, StrokeThickness = 1.6, Stroke = Theme.Faint, Fill = Theme.Card, IsHitTestVisible = false };
        var wash = new Shapes.Rectangle { RadiusX = 18, RadiusY = 18, Fill = new SolidColorBrush(Color.FromArgb(34, accent.R, accent.G, accent.B)), Opacity = 0, IsHitTestVisible = false };
        var glow = new Shapes.Rectangle { RadiusX = 18, RadiusY = 18, StrokeDashArray = new DoubleCollection { 5, 4 }, StrokeThickness = 2.4, Stroke = Theme.Accent, Opacity = 0, IsHitTestVisible = false };

        var icon = Icons.Make("drop", 38, Theme.Dim, 1.4); icon.HorizontalAlignment = HorizontalAlignment.Center;
        var title = Ui.Text("Seret file ke sini", 17, Theme.Text, FontWeights.SemiBold); title.HorizontalAlignment = HorizontalAlignment.Center;
        var idle = HeroIdleText();
        var sub = Ui.Text(idle, 12, Theme.Dim); sub.HorizontalAlignment = HorizontalAlignment.Center;
        var pick = Ui.Button("Pilih File…", Pick, primary: true); pick.HorizontalAlignment = HorizontalAlignment.Center; pick.Margin = new Thickness(0, 12, 0, 0); pick.Padding = new Thickness(16, 7, 16, 7);
        var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { icon, title.Pad(0, 6, 0, 2), sub, pick } };

        var scale = new ScaleTransform(1, 1);
        var host = new Grid { Height = 208, AllowDrop = true, Background = Brushes.Transparent, Margin = new Thickness(0, 0, 0, 16), RenderTransformOrigin = new Point(0.5, 0.5), RenderTransform = scale };
        host.Children.Add(rest); host.Children.Add(wash); host.Children.Add(glow); host.Children.Add(stack);

        int gen = 0; var on = false;
        void Reset()
        {
            if (!on) return; on = false;
            Anim.Cancel(glow, UIElement.OpacityProperty, 0); Anim.Tween(wash, UIElement.OpacityProperty, 1, 0, 140);
            Anim.Tween(scale, ScaleTransform.ScaleXProperty, scale.ScaleX, 1, 160); Anim.Tween(scale, ScaleTransform.ScaleYProperty, scale.ScaleY, 1, 160);
            icon.Opacity = 1; title.Text = "Seret file ke sini"; sub.Text = idle;
        }
        host.DragEnter += (_, e) =>
        {
            e.Effects = DragDropEffects.Copy; e.Handled = true; gen++;
            if (on) return; on = true;
            var files = (e.Data.GetData(DataFormats.FileDrop) as string[]) ?? Array.Empty<string>();
            var noun = SlicePlanner.PrimaryClass(files)?.Noun() ?? "file";
            title.Text = files.Length == 0 ? "Lepaskan untuk memproses" : files.Length == 1 ? $"1 {noun} siap diproses" : $"{files.Length} {noun} siap diproses";
            sub.Text = "Lepas di sini, lalu pilih aksinya";
            Anim.Tween(wash, UIElement.OpacityProperty, 0, 1, 160);
            Anim.Tween(scale, ScaleTransform.ScaleXProperty, 1, 1.015, 180); Anim.Tween(scale, ScaleTransform.ScaleYProperty, 1, 1.015, 180);
            // a soft pulse of the border while the file hovers; bounded (about 6 s at most) and cancelled the moment it leaves or drops
            glow.Opacity = 1;
            glow.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.35, 1, TimeSpan.FromMilliseconds(650)) { AutoReverse = true, RepeatBehavior = new RepeatBehavior(5), EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } });
        };
        host.DragOver += (_, e) => { e.Effects = DragDropEffects.Copy; e.Handled = true; };
        host.DragLeave += (_, _) => { var g = gen; Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Background, () => { if (g == gen) Reset(); }); };  // moving between children is a leave then an enter: only a real leave resets
        host.Drop += (_, e) => { Ui.TakeCopy(e); Reset(); if (e.Data.GetData(DataFormats.FileDrop) is string[] f) _m.Stage(f); };
        return host;
    }

    string HeroIdleText() { var w = _m.Settings.OpenWays(); return w.Count == 0 ? "folder juga boleh" : "atau buka Donut dari Explorer: " + string.Join("  ·  ", w); }

    void Pick()
    {
        var d = new Microsoft.Win32.OpenFileDialog { Multiselect = true, Title = "Pilih file" };
        if (d.ShowDialog(Window.GetWindow(this)) == true) _m.Stage(d.FileNames);
    }

    // ---- status strip

    UIElement Strip()
    {
        var s = _m.Settings; var recent = _m.Jobs.Recent; var running = _m.Jobs.Jobs.Count(j => j.State == JobState.Running);
        var last = recent.FirstOrDefault();
        var grid = new UniformGrid { Rows = 1, Margin = new Thickness(0, 0, -10, 22) };  // each card keeps a 10 px gap on its right; the last one's is cancelled here so the strip ends where the drop zone does
        var ways = s.OpenWays();
        grid.Children.Add(StatCard("keyboard", "Shortcut aktif", ways.Count == 0 ? "Dimatikan" : ways[0], ways.Count == 0 ? "Nyalakan di Pintasan & Gestur" : ways.Count > 1 ? $"+ {ways.Count - 1} cara lain · balik: {s.FlipWays()}" : $"Balik sisi: {s.FlipWays()}", CcPage.Shortcuts));
        grid.Children.Add(StatCard("cpu", "Engine & GPU", _m.Hardware.Name, (_m.Status.Ready ? "Siap dipakai" : "Perlu disiapkan") + (s.Device == DeviceMode.Cpu ? " · CPU saja" : " · Otomatis"), CcPage.Engines));
        grid.Children.Add(StatCard("check", "Aktivitas", running > 0 ? $"{running} berjalan" : recent.Count == 0 ? "Belum ada" : $"{recent.Count(r => r.Ok)} file selesai",
            last is null ? "Mulai dengan seret file" : $"{last.Label ?? "Terakhir"} · {PopoverView.Ago(last.Date)}", CcPage.Home));
        return grid;
    }

    UIElement StatCard(string icon, string label, string value, string sub, CcPage go)
    {
        var head = new StackPanel { Orientation = Orientation.Horizontal, Children = { Icons.Make(icon, 15, Theme.Accent, 1.8), Ui.Text(label, 11, Theme.Dim, FontWeights.SemiBold).Pad(7, 0, 0, 0) } };
        var col = new StackPanel { Children = { head, Ui.Text(value, 14.5, Theme.Text, FontWeights.SemiBold).Pad(0, 8, 0, 2), Ui.Text(sub, 11, Theme.Dim) } };
        var b = new Button { Content = col, Template = AppStyles.CardButtonTemplate, Background = Theme.Card, BorderBrush = Theme.Line, BorderThickness = new Thickness(1), Padding = new Thickness(14, 12, 14, 12), Margin = new Thickness(0, 0, 10, 0),
            HorizontalContentAlignment = HorizontalAlignment.Left, Cursor = System.Windows.Input.Cursors.Hand, ToolTip = $"Buka {PageTitle(go)}" };
        System.Windows.Automation.AutomationProperties.SetName(b, label);
        b.Click += (_, _) => SelectPage(go);
        return b;
    }

    // ---- queue and history

    UIElement JobCard(Job j)
    {
        var grid = new DockPanel { Margin = new Thickness(0, 8, 0, 8) };
        var cancel = new Button { Content = Icons.Make("close", 14, Theme.Dim), Background = Brushes.Transparent, BorderThickness = new Thickness(0), Padding = new Thickness(7), ToolTip = "Batalkan", Cursor = System.Windows.Input.Cursors.Hand, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 0, 0) };
        System.Windows.Automation.AutomationProperties.SetName(cancel, "Batalkan");
        cancel.Click += (_, _) => _m.Jobs.Cancel(j.Id); DockPanel.SetDock(cancel, Dock.Right); grid.Children.Add(cancel);
        var col = new StackPanel();
        col.Children.Add(Ui.Text(Path.GetFileName(j.Input.TrimEnd('\\', '/')), 13, Theme.Text, FontWeights.SemiBold));
        if (j.State == JobState.Queued) col.Children.Add(Ui.Text($"Menunggu giliran · {j.Title}", 11.5, Theme.Dim).Pad(0, 2, 0, 0));
        else
        {
            var parts = new[] { j.Title, j.Media is null || j.IsIndeterminate ? j.Verb : PopoverView.StageLabel(j.Stage), j.Eta() is { } e ? PopoverView.EtaText(e) : null, j.IsIndeterminate ? null : $"{(int)j.Pct}%" }.Where(p => p is not null);
            col.Children.Add(Ui.Text(string.Join(" · ", parts), 11.5, Theme.Dim).Pad(0, 2, 0, 0));
            col.Children.Add(j.IsIndeterminate ? new ProgressBar { IsIndeterminate = true, Height = 6, Margin = new Thickness(0, 8, 0, 0), Foreground = Theme.Accent } : Ui.Bar(j.Pct / 100).Pad(0, 8, 0, 0));
        }
        grid.Children.Add(col);
        return grid;
    }

    UIElement HistoryRow(RecentItem r)
    {
        var exist = r.Outputs.Where(o => File.Exists(o) || Directory.Exists(o)).ToList();
        var row = new DockPanel { Margin = new Thickness(0, 9, 0, 9) };

        var tone = r.Ok ? Theme.Ok : Theme.Bad; var c = ((SolidColorBrush)tone).Color;
        var badge = new Border { CornerRadius = new CornerRadius(8), Padding = new Thickness(9, 3, 9, 3), Background = new SolidColorBrush(Color.FromArgb(40, c.R, c.G, c.B)), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0), MinWidth = 62,
            Child = Ui.Text(r.Ok ? "Selesai" : "Gagal", 11, tone, FontWeights.SemiBold).Align(HorizontalAlignment.Center) };
        DockPanel.SetDock(badge, Dock.Left); row.Children.Add(badge);

        if (r.Ok && exist.Count > 0)
        {
            var open = new Button { Content = Ui.Text("Buka Folder", 11.5, Theme.Accent, FontWeights.SemiBold), Padding = new Thickness(10, 5, 10, 5), Background = Brushes.Transparent, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand, VerticalAlignment = VerticalAlignment.Center, ToolTip = "Tampilkan hasilnya di Explorer" };
            open.Click += (_, _) => PopoverView.ShowInExplorer(exist[0]);
            DockPanel.SetDock(open, Dock.Right); row.Children.Add(open);
            string? size = null;
            try { if (File.Exists(exist[0])) size = Bytes.Format(new FileInfo(exist[0]).Length); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            if (size is not null) { var t = Ui.Text(size, 11.5, Theme.Dim); t.VerticalAlignment = VerticalAlignment.Center; t.Margin = new Thickness(10, 0, 4, 0); DockPanel.SetDock(t, Dock.Right); row.Children.Add(t); }
        }
        var col = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        col.Children.Add(Ui.Text(r.Name, 13, Theme.Text));
        col.Children.Add(Ui.Text(r.Ok ? string.Join(" · ", new[] { r.Label, PopoverView.Ago(r.Date) }.Where(x => x is not null)) : r.Detail ?? "Gagal", 11.5, Theme.Dim).Pad(0, 1, 0, 0));
        row.ToolTip = r.Ok ? null : r.Detail;
        row.Children.Add(col);
        return row;
    }

    /// <summary>No history yet: how it works, in three steps.</summary>
    UIElement Steps()
    {
        var s = _m.Settings;
        var grid = new UniformGrid { Rows = 1 };
        void Step(int n, string icon, string title, string hint)
        {
            var num = new Border { Width = 26, Height = 26, CornerRadius = new CornerRadius(13), Background = Theme.Accent, HorizontalAlignment = HorizontalAlignment.Left, Child = Ui.Text(n.ToString(), 12.5, Theme.OnAccent, FontWeights.Bold).Align(HorizontalAlignment.Center).Center() };
            var col = new StackPanel { Margin = new Thickness(0, 0, 12, 0), Children = { num, Icons.Make(icon, 24, Theme.Text, 1.5).Align(HorizontalAlignment.Left).Pad(0, 12, 0, 0), Ui.Text(title, 13.5, Theme.Text, FontWeights.SemiBold).Pad(0, 8, 0, 2), Ui.Text(hint, 11.5, Theme.Dim, wrap: true) } };
            grid.Children.Add(col);
        }
        var first = s.OpenWays().FirstOrDefault();
        var key = s.ModifierWorks() && s.DragTriggerEnabled && s.DragModifier != DragModifier.None ? s.DragModifier.Title() : null;
        Step(1, "drop", "Seret File", "Tarik file atau folder dari Explorer atau Desktop, jangan dilepas dulu.");
        Step(2, "keyboard", key is not null ? $"Tahan {key}" : first is null ? "Pakai kotak di atas" : "Buka Donut",
            key is not null ? "Sambil terus menyeret. Seret dulu, baru tahan tombolnya, supaya hanya file itu yang ikut." : first is null ? "Pemicu Donut sedang mati di Pintasan & Gestur." : $"Caranya: {first}.");
        Step(3, "donut", "Lepas ke Irisan", "Donut muncul di kursor: lepas di format atau aksi yang kamu mau.");
        return Ui.Card(Ui.Stack(Ui.Text("Mulai dalam 3 langkah", 13, Theme.Text, FontWeights.SemiBold).Pad(0, 0, 0, 14), grid), new Thickness(20));
    }
}
