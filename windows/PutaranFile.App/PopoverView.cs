using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using PutaranFile.Core;
using EdgeMode = PutaranFile.Core.EdgeMode;
using Shapes = System.Windows.Shapes;

namespace PutaranFile.App;

/// <summary>The tray popover: Utama (setup card, drop zone, queue, Terakhir), Pengaturan, and the First-Run Quick Setup. Rebuilt from <see cref="AppModel"/> whenever it changes
/// (only while it is on screen: a hidden popover does no work at all).</summary>
sealed class PopoverView : Border
{
    public enum Tab { Main, Settings }
    public const double RowHeight = 44;

    readonly AppModel _m;
    readonly StackPanel _body = new() { Margin = new Thickness(16) };
    public Tab Current { get; set; } = Tab.Main;
    public Func<Window?> Owner { get; set; } = () => null;
    public Action? Quit { get; set; }
    public Action<bool>? Modal { get; set; }  // a native dialog is open: the popover must not close itself when it loses focus
    public Action? OpenControlCenter { get; set; }
    bool _live;

    public PopoverView(AppModel m)
    {
        _m = m;
        Width = 364; Background = Theme.Panel; CornerRadius = new CornerRadius(14); BorderBrush = Theme.Line; BorderThickness = new Thickness(1);
        Child = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = _body, MaxHeight = 720 };
        _m.Changed += () => { if (_live) Rebuild(); };
        Rebuild();
    }

    /// <summary>As tall as the screen allows (720 at most); longer content scrolls.</summary>
    public void FitHeight(double available) => ((ScrollViewer)Child).MaxHeight = Math.Clamp(available, 200, 720);

    /// <summary>Only a visible popover redraws: set false while hidden.</summary>
    public bool Live { get => _live; set { _live = value; if (value) Rebuild(); } }

    public void Rebuild()
    {
        Background = Theme.Panel; BorderBrush = Theme.Line;  // Tampilan can change light/dark and the accent at any time
        _body.Children.Clear();
        if (!_m.ShowQuickSetup)
            _body.Children.Add(Ui.Stack(Ui.Segments(new[] { ("Utama", Tab.Main), ("Pengaturan", Tab.Settings) }, Current, t => { Current = t; if (t == Tab.Settings) _m.RefreshUsage(); Rebuild(); })).Pad(0, 0, 0, 12));
        if (_m.ShowQuickSetup) _body.Children.Add(QuickSetup());
        else if (Current == Tab.Main) MainTab(_body);
        else SettingsTab();
        _body.Children.Add(Footer());
    }

    // ---- footer

    UIElement Footer()
    {
        var row = new DockPanel { Margin = new Thickness(0, 6, 0, 0) };
        var quit = Ui.Button("Keluar", () => Quit?.Invoke()); DockPanel.SetDock(quit, Dock.Right); row.Children.Add(quit);
        var ways = _m.Settings.OpenWays();
        row.Children.Add(Ui.Text(ways.Count > 0 ? $"Buka Donut dari Explorer: {string.Join("  ·  ", ways)}." : "Donut dimatikan di Pintasan & Gestur.", 11, Theme.Dim, wrap: true));
        var full = Ui.Button("Buka Pengaturan Lengkap…", () => OpenControlCenter?.Invoke()).Stretch().Pad(0, 8, 0, 0);
        return Ui.Stack(new Shapes.Rectangle { Height = 1, Fill = Theme.Line, Margin = new Thickness(0, 4, 0, 8) }, row, full);
    }

    // ---- Utama

    /// <summary>The home page: setup card, duplicate notice, drop zone, queue and Terakhir. The popover shows 4 recent rows, the Control Center more.</summary>
    internal void MainTab(Panel into, int recentRows = 4)
    {
        var _body = into;
        SetupAndNotices(_body);
        _body.Children.Add(DropZone());
        Rest(_body, recentRows);
    }

    /// <summary>The setup card and the duplicate-copies notice (the part of the home page above the drop zone).</summary>
    internal void SetupAndNotices(Panel _body)
    {
        if (!_m.Status.Ready || _m.SetupRunning || _m.SetupPhase is AppModel.Phase.Failed or AppModel.Phase.Cancelled) _body.Children.Add(SetupCard());
        if (_m.Duplicates.Count > 0)  // after an upgrade: offered once, never done behind the user's back
        {
            var dupBytes = _m.Duplicates.Sum(d => d.Bytes);
            var note = Ui.Stack(Ui.Text($"Ada salinan ganda dari versi lama (±{Bytes.Format(dupBytes)})", 12.5), Ui.Text("App sudah membawa file yang sama; yang di folder data tidak terpakai lagi.", 11, Theme.Dim, wrap: true).Pad(0, 2, 0, 6),
                Ui.Button("Bersihkan", () => Confirm("salinan ganda", dupBytes, _m.CleanDuplicates)));
            _body.Children.Add(new Border { Child = note, Background = new SolidColorBrush(Color.FromArgb(26, 232, 137, 12)), CornerRadius = new CornerRadius(12), Padding = new Thickness(10), Margin = new Thickness(0, 0, 0, 12) });
        }
    }

    void Rest(Panel _body, int recentRows)
    {
        if (_m.Pending.Count > 0) _body.Children.Add(Chips());
        if (_m.Notice is { } n) _body.Children.Add(Ui.Text(n, 11.5, Theme.Warn, wrap: true).Pad(0, 0, 0, 10));

        var jobs = _m.Jobs.Jobs;
        if (jobs.Count > 0)
        {
            var running = jobs.Count(j => j.State == JobState.Running);
            var s = Ui.Stack(Ui.Text(running > 0 ? $"Berjalan · {running} aktif, {jobs.Count - running} antre" : "Antrean", 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 0, 0, 6));
            foreach (var j in jobs) s.Children.Add(JobRow(j));
            _body.Children.Add(s.Pad(0, 0, 0, 10));
        }
        var recent = _m.Jobs.Recent;
        if (recent.Count > 0)
        {
            var list = new StackPanel();
            foreach (var r in recent) list.Children.Add(RecentRow(r));
            _body.Children.Add(Ui.Stack(Ui.Text("Terakhir", 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 0, 0, 6),
                // explicit height (a ScrollViewer has none of its own): 4 whole rows, more scroll
                new ScrollViewer { Content = list, Height = Math.Min(recent.Count, recentRows) * RowHeight, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }));
        }
    }

    internal UIElement SetupCard()
    {
        var s = new StackPanel();
        s.Children.Add(Ui.Text($"Siapkan PutaranFile · {_m.Settings.Profile.Title()}", 12, Theme.Text, FontWeights.SemiBold).Pad(0, 0, 0, 6));
        foreach (var i in _m.Status.Items)
        {
            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
            var ic = Icons.Make(i.Ok ? "check" : "warn", 16, i.Ok ? Theme.Ok : Theme.Warn); ic.VerticalAlignment = VerticalAlignment.Top; ic.Margin = new Thickness(0, 2, 8, 0);
            DockPanel.SetDock(ic, Dock.Left); row.Children.Add(ic);
            var col = Ui.Stack(Ui.Text(i.Title, 12.5), Ui.Text(i.Detail, 11, Theme.Dim, wrap: true));
            if (i.Fix is { } fix)
            {
                var cmd = new DockPanel { Margin = new Thickness(0, 3, 0, 0) };
                var copy = Ui.Button("Salin", () => { try { Clipboard.SetText(fix); } catch (System.Runtime.InteropServices.COMException) { } }); DockPanel.SetDock(copy, Dock.Right); cmd.Children.Add(copy);
                var t = Ui.Text(fix, 10.5, Theme.Text); t.FontFamily = new FontFamily("Cascadia Mono, Consolas"); t.ToolTip = fix; cmd.Children.Add(t);
                col.Children.Add(cmd);
            }
            row.Children.Add(col);
            s.Children.Add(row);
        }
        switch (_m.SetupPhase)
        {
            case AppModel.Phase.Running:
                s.Children.Add(Ui.Text($"{_m.SetupLabel} · {(int)(_m.SetupProgress * 100)}%", 11, Theme.Dim));
                s.Children.Add(Ui.Bar(_m.SetupProgress).Pad(0, 4, 0, 8));
                s.Children.Add(Ui.Button("Batal", _m.CancelSetup));
                break;
            case AppModel.Phase.Failed:
                s.Children.Add(Ui.Text(_m.SetupError ?? "Gagal.", 11, Theme.Bad, wrap: true).Pad(0, 0, 0, 6));
                s.Children.Add(Ui.Button("Coba Lagi", _m.StartSetup, enabled: _m.Status.CanPrepare));
                break;
            case AppModel.Phase.Cancelled:
                s.Children.Add(Ui.Text("Dibatalkan. Unduhan yang sudah masuk dilanjutkan saat Anda mencoba lagi.", 11, Theme.Dim, wrap: true).Pad(0, 0, 0, 6));
                s.Children.Add(Ui.Button("Siapkan Engine", _m.StartSetup, enabled: _m.Status.CanPrepare));
                break;
            default: s.Children.Add(Ui.Button("Siapkan Engine", _m.StartSetup, enabled: _m.Status.CanPrepare)); break;
        }
        return new Border { Child = s, Background = new SolidColorBrush(Color.FromArgb(26, 232, 137, 12)), CornerRadius = new CornerRadius(12), Padding = new Thickness(10), Margin = new Thickness(0, 0, 0, 12) };
    }

    UIElement DropZone()
    {
        var inner = Ui.Stack(Icons.Make("drop", 22, Theme.Dim), Ui.Text("Lepas file atau folder di sini, lalu pilih aksinya", 12.5, Theme.Dim, wrap: true).Pad(0, 4, 0, 6),
            Ui.Button("Pilih File…", () =>
            {
                Modal?.Invoke(true);
                var d = new Microsoft.Win32.OpenFileDialog { Multiselect = true, Title = "Pilih file" };
                if (d.ShowDialog(Owner()) == true) _m.Stage(d.FileNames);
                Modal?.Invoke(false);
            }));
        foreach (var c in inner.Children.OfType<FrameworkElement>()) c.HorizontalAlignment = HorizontalAlignment.Center;
        var zone = new Border { Child = inner, Background = Theme.Card, CornerRadius = new CornerRadius(14), Padding = new Thickness(14), MinHeight = 104, AllowDrop = true, Margin = new Thickness(0, 0, 0, 12),
            BorderBrush = Theme.Faint, BorderThickness = new Thickness(1.5) };
        zone.DragEnter += (_, e) => { zone.BorderBrush = Theme.Accent; e.Effects = DragDropEffects.Copy; e.Handled = true; };
        zone.DragOver += (_, e) => { e.Effects = DragDropEffects.Copy; e.Handled = true; };
        zone.DragLeave += (_, _) => zone.BorderBrush = Theme.Faint;
        zone.Drop += (_, e) => { zone.BorderBrush = Theme.Faint; if (e.Data.GetData(DataFormats.FileDrop) is string[] f) _m.Stage(f); Ui.TakeCopy(e); };
        return zone;
    }

    /// <summary>What can be done with the files dropped on the popover: Side A as chips, Side B under "Lainnya".</summary>
    internal UIElement Chips()
    {
        var a = SlicePlanner.Slices(Side.A, _m.Pending, _m.Settings, _m.Access); var b = SlicePlanner.Slices(Side.B, _m.Pending, _m.Settings, _m.Access);
        var head = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var x = Ui.Button("✕", _m.ClearPending); DockPanel.SetDock(x, Dock.Right); head.Children.Add(x);
        head.Children.Add(Ui.Text($"{_m.Pending.Count} file · pilih aksi", 11.5, Theme.Dim, FontWeights.SemiBold));
        var wrap = new WrapPanel();
        var files = _m.Pending.ToList();
        foreach (var s in a)
        {
            var sl = s; var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(Icons.Make(sl.Symbol, 14, Theme.Text)); row.Children.Add(Ui.Text(sl.Title, 12).Pad(5, 0, 0, 0));
            var btn = new Button { Content = row, Padding = new Thickness(9, 5, 9, 5), Margin = new Thickness(0, 0, 6, 6), ToolTip = sl.Detail ?? sl.Title, Background = Theme.Card, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand };
            btn.Click += (_, _) => _m.Choose(sl, files);
            wrap.Children.Add(btn);
        }
        if (b.Count > 0)
        {
            var more = new Button { Content = Ui.Text("Lainnya ▾", 12), Padding = new Thickness(9, 5, 9, 5), Margin = new Thickness(0, 0, 6, 6), Background = Theme.Card, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand };
            more.Click += (_, _) =>
            {
                var menu = new ContextMenu { PlacementTarget = more };
                foreach (var s in b) { var sl = s; var mi = new MenuItem { Header = sl.Title }; mi.Click += (_, _) => _m.Choose(sl, files); menu.Items.Add(mi); }
                menu.IsOpen = true;
            };
            wrap.Children.Add(more);
        }
        return Ui.Stack(head, wrap).Pad(0, 0, 0, 10);
    }

    internal static string StageLabel(string s) => s switch { "mask" => "Mencari objek", "matting" => "Memisahkan latar", "encode" => "Menyimpan", "download" => "Mengunduh", _ => "Memproses" };
    internal static string EtaText(TimeSpan t) => t.TotalSeconds >= 90 ? $"±{(int)Math.Round(t.TotalMinutes)} mnt" : $"±{Math.Max((int)Math.Round(t.TotalSeconds), 1)} dtk";

    UIElement JobRow(Job j)
    {
        var grid = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var cancel = new Button { Content = Icons.Make("close", 14, Theme.Dim), Background = Brushes.Transparent, BorderThickness = new Thickness(0), ToolTip = "Batalkan", Cursor = System.Windows.Input.Cursors.Hand, VerticalAlignment = VerticalAlignment.Center };
        cancel.Click += (_, _) => _m.Jobs.Cancel(j.Id); DockPanel.SetDock(cancel, Dock.Right); grid.Children.Add(cancel);
        var col = new StackPanel();
        col.Children.Add(Ui.Text(Path.GetFileName(j.Input.TrimEnd('\\', '/')), 12.5));
        if (j.State == JobState.Queued) col.Children.Add(Ui.Text($"Menunggu giliran · {j.Title}", 11, Theme.Dim));
        else
        {
            var parts = new[] { j.Title, j.Media is null || j.IsIndeterminate ? j.Verb : StageLabel(j.Stage), j.Eta() is { } e ? EtaText(e) : null }.Where(p => p is not null);
            col.Children.Add(Ui.Text(string.Join(" · ", parts), 11, Theme.Dim));
            col.Children.Add(j.IsIndeterminate ? new ProgressBar { IsIndeterminate = true, Height = 6, Margin = new Thickness(0, 4, 0, 0), Foreground = Theme.Accent } : Ui.Bar(j.Pct / 100).Pad(0, 4, 0, 0));
        }
        grid.Children.Add(col);
        return grid;
    }

    internal static string Ago(DateTime d)
    {
        var s = DateTime.Now - d;
        return s.TotalSeconds < 60 ? "baru saja" : s.TotalMinutes < 60 ? $"{(int)s.TotalMinutes} mnt lalu" : s.TotalHours < 24 ? $"{(int)s.TotalHours} jam lalu" : d.ToString("d MMM HH:mm");
    }

    UIElement RecentRow(RecentItem r)
    {
        var row = new DockPanel { Height = RowHeight };
        var ic = Icons.Make(r.Ok ? "check" : "warn", 16, r.Ok ? Theme.Ok : Theme.Warn); ic.Margin = new Thickness(0, 0, 8, 0); ic.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(ic, Dock.Left); row.Children.Add(ic);
        var exist = r.Outputs.Where(o => File.Exists(o) || Directory.Exists(o)).ToList();
        if (r.Ok && exist.Count > 0)
        {
            var show = new Button { Content = Ui.Text("Tampilkan", 11, Theme.Accent), Background = Brushes.Transparent, BorderThickness = new Thickness(0), ToolTip = "Tampilkan di Explorer", Cursor = System.Windows.Input.Cursors.Hand, VerticalAlignment = VerticalAlignment.Center };
            show.Click += (_, _) => ShowInExplorer(exist[0]);
            DockPanel.SetDock(show, Dock.Right); row.Children.Add(show);
        }
        var col = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        col.Children.Add(Ui.Text(r.Name, 12.5));
        col.Children.Add(Ui.Text(r.Ok ? string.Join(" · ", new[] { r.Label, Ago(r.Date) }.Where(x => x is not null)) : r.Detail ?? "Gagal", 11, Theme.Dim));
        row.ToolTip = r.Ok ? null : r.Detail;
        row.Children.Add(col);
        return row;
    }

    /// <summary>"Show in Explorer": opens a folder window with the result selected (the path is one quoted argument; explorer parses /select itself).</summary>
    public static void ShowInExplorer(string path)
    {
        try { Process.Start(new ProcessStartInfo("explorer.exe") { Arguments = $"/select,\"{path}\"", UseShellExecute = true }); }
        catch (System.ComponentModel.Win32Exception) { }
    }

    // ---- Pengaturan

    internal UIElement OutputFolder()
    {
        var s = new StackPanel();
        s.Children.Add(Ui.Segments(new[] { ("Folder yang sama", false), ("Folder khusus", true) }, _m.Settings.OutputFolder is not null, custom =>
        {
            if (!custom) _m.Edit(x => x.OutputFolder = null); else if (_m.Settings.OutputFolder is null) ChooseFolder();
        }));
        s.Children.Add(_m.Settings.OutputFolder is { } f
            ? new DockPanel { Margin = new Thickness(0, 6, 0, 0), Children = { Ui.Button("Ganti…", ChooseFolder).Dock(Dock.Right), Ui.Text(f, 11, Theme.Dim) } }
            : Ui.Text("Hasil disimpan di samping file sumber.", 11, Theme.Dim).Pad(0, 6, 0, 0));
        return s;
    }

    void ChooseFolder()
    {
        Modal?.Invoke(true);
        var d = new Microsoft.Win32.OpenFolderDialog { Title = "Pilih folder hasil" };
        if (d.ShowDialog(Owner()) == true) _m.Edit(x => x.OutputFolder = d.FolderName);
        Modal?.Invoke(false);
    }

    internal UIElement Level<T>(string title, IEnumerable<(string, T)> options, T current, Action<AppSettings, T> set, string? hint = null) where T : notnull =>
        Ui.Section(title, Ui.Segments(options, current, v => _m.Edit(s => set(s, v))), hint is null ? new Border() : Ui.Text(hint, 11, Theme.Dim, wrap: true).Pad(0, 6, 0, 0));

    void SettingsTab()
    {
        var s = _m.Settings;
        _body.Children.Add(Level("Ketajaman Potongan (Remove BG)", Enum.GetValues<EdgeMode>().Select(e => (e.Title(), e)), s.Edge, (x, v) => x.Edge = v, EdgeHint(s.Edge)));
        var video = new StackPanel();
        foreach (var p in PresetInfo.Offered)
        {
            var pp = p; var on = s.Video == pp;
            var rb = new Button { Background = Brushes.Transparent, BorderThickness = new Thickness(0), HorizontalContentAlignment = HorizontalAlignment.Left, Cursor = System.Windows.Input.Cursors.Hand, Padding = new Thickness(0, 3, 0, 3),
                Content = Ui.Text((on ? "◉  " : "○  ") + pp.Title(), 12.5, on ? Theme.Text : Theme.Dim, on ? FontWeights.SemiBold : null) };
            rb.Click += (_, _) => _m.Edit(x => x.Video = pp);
            video.Children.Add(rb);
        }
        _body.Children.Add(Ui.Section("Format Video Remove BG", video, Ui.Text(s.Video.Hint(), 11, Theme.Dim, wrap: true).Pad(0, 4, 0, 0)));
        _body.Children.Add(Level("Tingkat Kompresi (Kompres)", Enum.GetValues<CompressLevel>().Select(e => (e.Title(), e)), s.Compress, (x, v) => x.Compress = v, CompressHint(s.Compress)));
        _body.Children.Add(Ui.Section("Lokasi Output", OutputFolder()));
        _body.Children.Add(Ui.Section("Perangkat", Ui.Segments(new[] { ("Otomatis (Disarankan)", DeviceMode.Auto), ("CPU saja", DeviceMode.Cpu) }, s.Device, d => _m.Edit(x => x.Device = d)),
            Ui.Text($"{_m.Hardware.Name} · " + string.Join(" · ", _m.Hardware.Lines()), 11, Theme.Dim, wrap: true).Pad(0, 6, 0, 0)));
        _body.Children.Add(Storage_());
        _body.Children.Add(Ui.Section("Menu Klik Kanan Explorer",
            Ui.Text(_m.MenuInstalled ? "Terpasang: \"Remove BG Pro (PutaranFile)\" pada foto dan video (Windows 11: Show more options)." : "Tambahkan \"Remove BG Pro (PutaranFile)\" ke klik kanan foto dan video. Tanpa hak admin.", 11, Theme.Dim, wrap: true).Pad(0, 0, 0, 6),
            Ui.Button(_m.MenuInstalled ? "Hapus dari Menu" : "Pasang ke Menu", () => _m.SetMenu(!_m.MenuInstalled))));
        _body.Children.Add(Ui.Button("Buka Pengaturan Awal…", () => { _m.ShowQuickSetup = true; Rebuild(); }));
        _body.Children.Add(Ui.Text("Seret tetap satu langkah: pengaturan ini hanya menentukan nilai bawaan di baliknya.", 10.5, Theme.Faint, wrap: true).Pad(0, 10, 0, 0));
    }

    internal static string EdgeHint(EdgeMode e) => e switch { EdgeMode.Halus => "Tepi lembut. Untuk rambut dan bulu.", EdgeMode.Standar => "Seimbang. Cocok untuk kebanyakan foto.", _ => "Tepi rapat tanpa sisa latar. Untuk produk bertepi tegas." };
    internal static string CompressHint(CompressLevel c) => c switch
    {
        CompressLevel.Ringan => "Kualitas tinggi, ukuran turun halus. Nyaris tak terlihat bedanya.", CompressLevel.Seimbang => "Terbaik untuk sehari-hari: ukuran turun jauh, kualitas tetap enak dilihat.",
        _ => "Sekecil mungkin untuk kirim lewat chat atau unggah. Detail halus bisa berkurang.",
    };

    /// <summary>Kelola Penyimpanan: what the runtime uses, and the two things to throw away.</summary>
    internal UIElement Storage_()
    {
        var s = new StackPanel();
        if (_m.Usage is { } u)
        {
            s.Children.Add(Ui.Text($"PutaranFile memakai {Bytes.Format(u.Total)}" + (u.Bundled > 0 ? $" di folder data, dan {Bytes.Format(u.Bundled)} di dalam app" : ""), 12.5, wrap: true).Pad(0, 0, 0, 4));
            foreach (var (name, bytes) in new[] { ("Konverter filee", u.Filee), ("Model Foto (BiRefNet)", u.PhotoModel), ("Mesin Python (Foto)", u.Engine), ("Modul Video (PyTorch, MatAnyone)", u.Video) })
                s.Children.Add(new DockPanel { Children = { Ui.Text(Bytes.Format(bytes), 11, Theme.Dim).Dock(Dock.Right), Ui.Text(name, 11) } });
            if (_m.Duplicates.Count > 0)
            {
                var dupBytes = _m.Duplicates.Sum(d => d.Bytes);
                s.Children.Add(Ui.Text($"Salinan ganda: {string.Join(", ", _m.Duplicates.Select(d => d.Title))} · ±{Bytes.Format(dupBytes)}", 11, Theme.Warn, wrap: true).Pad(0, 8, 0, 0));
                s.Children.Add(Ui.Text("Versi lama meninggalkan salinan yang kini sudah ada di dalam app. App memakai yang di dalam app.", 10.5, Theme.Dim, wrap: true).Pad(0, 2, 0, 4));
                s.Children.Add(Ui.Button("Bersihkan Salinan Ganda", () => Confirm("salinan ganda", dupBytes, _m.CleanDuplicates)));
            }
            if (_m.CanUpgradeCuda) s.Children.Add(CudaUpgrade().Pad(0, 8, 0, 0));
            var buttons = new WrapPanel { Margin = new Thickness(0, 8, 0, 0) };
            buttons.Children.Add(Ui.Button("Hapus Modul Video", () => Confirm("modul Video", u.Video, _m.RemoveVideo), enabled: u.Video > 0));
            buttons.Children.Add(Ui.Button("Hapus Semua AI", () => Confirm("semua mesin dan model AI", u.PhotoModel + u.Engine + u.Video, _m.RemoveAi), enabled: u.PhotoModel + u.Engine + u.Video > 0));
            s.Children.Add(buttons);
        }
        else s.Children.Add(Ui.Text("Menghitung…", 11, Theme.Dim));
        if (_m.StorageNote is { } n) s.Children.Add(Ui.Text(n, 11, Theme.Warn, wrap: true).Pad(0, 4, 0, 0));
        return Ui.Section("Penyimpanan", s);
    }

    void Confirm(string what, long bytes, Action doIt)
    {
        Modal?.Invoke(true);
        var r = MessageBox.Show($"Hapus {what}?\n\nMembebaskan ±{Bytes.Format(bytes)}. Bisa dipasang lagi kapan saja lewat Siapkan Engine.", "PutaranFile", MessageBoxButton.OKCancel, MessageBoxImage.Question);
        Modal?.Invoke(false);
        if (r == MessageBoxResult.OK) doIt();
    }

    // ---- First-Run Quick Setup

    internal UIElement QuickSetup()
    {
        var s = _m.Settings;
        var root = new StackPanel();
        root.Children.Add(Ui.Text("Selamat datang di PutaranFile", 15, Theme.Text, FontWeights.SemiBold));
        root.Children.Add(Ui.Text("Semua sudah terisi pilihan yang disarankan. Bisa diubah nanti di Pengaturan.", 11.5, Theme.Dim, wrap: true).Pad(0, 2, 0, 12));

        // 1. hardware: what is detected, which mode is active, the override
        var hw = new StackPanel();
        var head = new StackPanel { Orientation = Orientation.Horizontal }; head.Children.Add(Icons.Make("cpu", 18, Theme.Text)); head.Children.Add(Ui.Text(_m.Hardware.Name, 13, Theme.Text, FontWeights.SemiBold).Pad(8, 0, 0, 0));
        hw.Children.Add(head);
        foreach (var l in _m.Hardware.Lines()) hw.Children.Add(Ui.Text(l, 11.5, Theme.Dim).Pad(0, 3, 0, 0));
        hw.Children.Add(Ui.Segments(new[] { ("Otomatis (Disarankan)", DeviceMode.Auto), ("CPU saja", DeviceMode.Cpu) }, s.Device, d => _m.Edit(x => x.Device = d)).Pad(0, 8, 0, 0));
        root.Children.Add(Card("Perangkat dan akselerasi", hw));

        // 2. engine package
        root.Children.Add(Card("Paket engine (hemat penyimpanan)", ProfilePicker()));

        // 3. the four main settings
        var main = new StackPanel();
        main.Children.Add(Ui.Text("Tingkat kompresi", 11.5).Pad(0, 0, 0, 3));
        main.Children.Add(Ui.Segments(Enum.GetValues<CompressLevel>().Select(e => (e.Title(), e)), s.Compress, v => _m.Edit(x => x.Compress = v)).Pad(0, 0, 0, 8));
        main.Children.Add(Ui.Text("Format video Remove BG", 11.5).Pad(0, 0, 0, 3));
        main.Children.Add(Ui.Segments(PresetInfo.Offered.Select(p => (p.ShortTitle(), p)), s.Video, v => _m.Edit(x => x.Video = v)).Pad(0, 0, 0, 8));
        main.Children.Add(Ui.Text("Ketajaman potongan", 11.5).Pad(0, 0, 0, 3));
        main.Children.Add(Ui.Segments(Enum.GetValues<EdgeMode>().Select(e => (e.Title(), e)), s.Edge, v => _m.Edit(x => x.Edge = v)).Pad(0, 0, 0, 8));
        main.Children.Add(Ui.Text("Lokasi simpan output", 11.5).Pad(0, 0, 0, 3));
        main.Children.Add(OutputFolder());
        root.Children.Add(Card("Pengaturan utama", main));

        if (_m.CanUpgradeCuda) root.Children.Add(Card("Akselerasi video", CudaUpgrade()));
        if (_m.Status.Ready)  // everything the chosen profile needs is already here: review the defaults and go
            root.Children.Add(Ui.Button("Mulai Pakai", () => _m.FinishQuickSetup(false), primary: true).Stretch());
        else
        {
            root.Children.Add(Ui.Button("Simpan & Siapkan Engine", () => _m.FinishQuickSetup(true), primary: true).Stretch());
            root.Children.Add(Ui.Button("Simpan & Lewati Dulu", () => _m.FinishQuickSetup(false)).Stretch().Pad(0, 6, 0, 0));
        }
        return root;
    }

    /// <summary>The three engine packages as radio rows (Quick Setup and the Control Center's Engine page).</summary>
    internal UIElement ProfilePicker()
    {
        var s = _m.Settings;
        var pk = new StackPanel();
        foreach (var p in Enum.GetValues<StorageProfile>())
        {
            var pp = p; var on = s.Profile == pp;
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            var text = Ui.Stack(Ui.Text($"{pp.Title()} · {ProfileState(pp)}", 12.5, Theme.Text, on ? FontWeights.SemiBold : null), Ui.Text(pp.Detail(), 11, Theme.Dim, wrap: true));
            text.MaxWidth = 280;
            row.Children.Add(Ui.Text(on ? "◉" : "○", 14, on ? Theme.Accent : Theme.Dim).Pad(0, 0, 8, 0)); row.Children.Add(text);
            var b = new Button { Content = row, Background = Brushes.Transparent, BorderThickness = new Thickness(0), HorizontalContentAlignment = HorizontalAlignment.Left, Padding = new Thickness(0, 4, 0, 4), Cursor = System.Windows.Input.Cursors.Hand };
            b.Click += (_, _) => _m.Edit(x => x.Profile = pp);
            pk.Children.Add(b);
        }
        if (Runtime.FreeBytes(Runtime.Home()) is { } free) pk.Children.Add(Ui.Text($"Ruang kosong: {Bytes.Format(free)}", 10.5, Theme.Faint).Pad(0, 4, 0, 0));
        return pk;
    }

    /// <summary>"Siap Pakai (Bundled)" when the app package covers the profile (nothing to download), "Terpasang" for an earlier install, else what it would download.</summary>
    internal static string ProfileState(StorageProfile p)
    {
        var st = Setup.Status(p);
        if (st.Ready) return st.Items.All(i => i.Bundled) ? "Siap Pakai (Bundled)" : "Terpasang";
        return $"unduh ±{Bytes.Format(Setup.DownloadBytes(p))}";
    }

    /// <summary>Optional: the Full package ships PyTorch for the CPU; an NVIDIA GPU runs the video model much faster on CUDA (a ±2,7 GB download into app data).</summary>
    internal StackPanel CudaUpgrade() => Ui.Stack(
        Ui.Text("PC ini punya GPU NVIDIA. Video berjalan di CPU sampai PyTorch CUDA dipasang (unduhan besar, sekali saja).", 11, Theme.Dim, wrap: true).Pad(0, 0, 0, 6),
        Ui.Button("Upgrade Video ke Akselerasi CUDA", () => { _m.UpgradeVideoToCuda(); }, enabled: !_m.SetupRunning));

    /// <summary>Disk each profile takes on this PC. Core/Photo/Full(CPU) are MEASURED by windows-e2e (run 47192210404: 370 / 1888 / 3424 MB, nothing left in .downloads);
    /// the NVIDIA figure (CUDA PyTorch wheel) is an estimate, CI has no GPU. Re-measure when requirements.*.lock.txt change.</summary>
    long EstimateFor(StorageProfile p) => p switch
    {
        StorageProfile.Core => 370_000_000,
        StorageProfile.Photo => 1_890_000_000,
        _ => _m.Hardware.Vendor == "nvidia" ? 7_000_000_000 : 3_430_000_000,
    };

    internal static UIElement Card(string title, UIElement content) => Ui.Card(Ui.Stack(Ui.Text(title, 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 0, 0, 6), content));
}

static class UiExt
{
    public static T Pad<T>(this T e, double l, double t, double r, double b) where T : FrameworkElement { e.Margin = new Thickness(l, t, r, b); return e; }
    public static T Dock<T>(this T e, System.Windows.Controls.Dock d) where T : UIElement { DockPanel.SetDock(e, d); return e; }
    public static T Center<T>(this T e) where T : FrameworkElement { e.VerticalAlignment = VerticalAlignment.Center; return e; }
    public static T Width<T>(this T e, double w) where T : FrameworkElement { e.Width = w; return e; }
    public static T Align<T>(this T e, HorizontalAlignment a) where T : FrameworkElement { e.HorizontalAlignment = a; return e; }
    public static Button Stretch(this Button b) { b.HorizontalAlignment = HorizontalAlignment.Stretch; b.Margin = new Thickness(0); return b; }
}
