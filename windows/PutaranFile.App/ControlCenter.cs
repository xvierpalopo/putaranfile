using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using PutaranFile.Core;
using EdgeMode = PutaranFile.Core.EdgeMode;
using Shapes = System.Windows.Shapes;

namespace PutaranFile.App;

/// <summary>The desktop window: a sidebar and six pages. Closing it only hides it (the tray app and drag-to-Donut keep running) unless the user chose to quit instead.
/// A hidden window does no work at all: it rebuilds only while it is visible.</summary>
sealed class ControlCenterWindow : Window
{
    public ControlCenterView View { get; }
    public bool AllowClose { get; set; }  // set when the app itself is quitting
    readonly AppModel _m;

    public ControlCenterWindow(AppModel m)
    {
        _m = m;
        Title = "PutaranFile"; Width = 1040; Height = 700; MinWidth = 900; MinHeight = 560; WindowStartupLocation = WindowStartupLocation.CenterScreen;
        View = new ControlCenterView(m); Content = View;
        Background = Theme.Panel;
        SourceInitialized += (_, _) => Win32.UseDarkTitleBar(this, !Theme.Light);
        Closing += (_, e) =>
        {
            if (AllowClose) return;
            if (LaunchMode.CloseKeepsRunning(_m.Settings)) { e.Cancel = true; View.Live = false; Hide(); }
            else System.Windows.Application.Current.Shutdown();
        };
        View.Themed += () => { Background = Theme.Panel; Win32.UseDarkTitleBar(this, !Theme.Light); };
    }

    public void ShowAndFocus()
    {
        View.Live = true;
        if (!IsVisible) Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }
}

enum CcPage { Home, General, Shortcuts, Donut, Theme, Engines }

/// <summary>Everything on the six pages edits <see cref="AppModel.Settings"/> (saved on every change) or reuses the popover's own pieces, so the two never disagree.</summary>
sealed class ControlCenterView : Grid
{
    readonly AppModel _m;
    readonly PopoverView _pages;  // the popover's page builders (drop zone, queue, setup card, storage…): never shown, only asked for pieces
    readonly StackPanel _side = new() { Margin = new Thickness(12, 0, 12, 12) };
    readonly ScrollViewer _scroll = new() { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    readonly Border _sideBorder = new() { Width = 220 };
    bool _live;
    DonutCategory _cat = DonutCategory.Foto;
    Side _donutSide = Side.A;

    public CcPage Current { get; set; } = CcPage.Home;
    public event Action? Themed;

    public ControlCenterView(AppModel m)
    {
        _m = m;
        _pages = new PopoverView(m);
        ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _sideBorder.Child = _side; SetColumn(_scroll, 1);
        Children.Add(_sideBorder); Children.Add(_scroll);
        _m.Changed += () => { if (_live) Rebuild(); };
        Rebuild();
    }

    /// <summary>Only a visible window redraws.</summary>
    public bool Live { get => _live; set { _live = value; if (value) { _pages.Owner = () => Window.GetWindow(this); if (Current == CcPage.Engines) _m.RefreshUsage(); Rebuild(); } } }

    static string Version => typeof(ControlCenterView).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "0.4.0";

    static string PageTitle(CcPage p) => p switch
    {
        CcPage.Home => "Beranda", CcPage.General => "Umum", CcPage.Shortcuts => "Pintasan & Gestur", CcPage.Donut => "Lingkaran Donut", CcPage.Theme => "Tampilan", _ => "Engine & Tentang",
    };
    static string PageIcon(CcPage p) => p switch { CcPage.Home => "home", CcPage.General => "gear", CcPage.Shortcuts => "keyboard", CcPage.Donut => "donut", CcPage.Theme => "palette", _ => "cpu" };

    public void Rebuild()
    {
        Background = Theme.Panel; Themed?.Invoke();
        _sideBorder.Background = Theme.Card;
        _side.Children.Clear();
        var brand = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(8, 22, 0, 18) };
        brand.Children.Add(Icons.Make("donut", 22, Theme.Accent, 1.8)); brand.Children.Add(Ui.Text("PutaranFile", 15, Theme.Text, FontWeights.SemiBold).Pad(8, 0, 0, 0));
        _side.Children.Add(brand);
        foreach (var p in Enum.GetValues<CcPage>())
        {
            var page = p; var on = Current == page;
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(Icons.Make(PageIcon(page), 18, on ? Theme.Accent : Theme.Text)); row.Children.Add(Ui.Text(PageTitle(page), 13, on ? Theme.Accent : Theme.Text, on ? FontWeights.SemiBold : null).Pad(10, 0, 0, 0));
            var accent = Theme.Accent is SolidColorBrush ab ? ab.Color : Colors.DodgerBlue;
            var b = new Button { Content = row, HorizontalContentAlignment = HorizontalAlignment.Left, Padding = new Thickness(10, 8, 10, 8), Margin = new Thickness(0, 0, 0, 3), BorderThickness = new Thickness(0),
                Background = on ? new SolidColorBrush(Color.FromArgb(44, accent.R, accent.G, accent.B)) : Brushes.Transparent, Cursor = System.Windows.Input.Cursors.Hand, Template = NavTemplate() };
            System.Windows.Automation.AutomationProperties.SetName(b, PageTitle(page));
            b.Click += (_, _) => { Current = page; if (page == CcPage.Engines) _m.RefreshUsage(); Rebuild(); _scroll.ScrollToTop(); };
            _side.Children.Add(b);
        }
        _side.Children.Add(Ui.Text($"v{Version}", 11, Theme.Faint).Pad(10, 14, 0, 0));

        var content = new StackPanel { Margin = new Thickness(30, 26, 30, 30), MaxWidth = Current is CcPage.Donut or CcPage.Theme ? 880 : 680, HorizontalAlignment = HorizontalAlignment.Left };
        if (_m.ShowQuickSetup)  // first run: the Quick Setup is the whole window
        {
            content.MaxWidth = 440; content.HorizontalAlignment = HorizontalAlignment.Center;
            content.Children.Add(_pages.QuickSetup());
        }
        else
        {
            content.Children.Add(Ui.Text(PageTitle(Current), 22, Theme.Text, FontWeights.SemiBold).Pad(0, 0, 0, 14));
            switch (Current)
            {
                case CcPage.Home: _pages.MainTab(content, 8); break;
                case CcPage.General: General(content); break;
                case CcPage.Shortcuts: Shortcuts(content); break;
                case CcPage.Donut: DonutEditor(content); break;
                case CcPage.Theme: ThemePage(content); break;
                default: Engines(content); break;
            }
        }
        _scroll.Content = content;
    }

    static ControlTemplate NavTemplate()
    {
        var t = new ControlTemplate(typeof(Button));
        var border = new FrameworkElementFactory(typeof(Border));
        border.SetBinding(Border.BackgroundProperty, new System.Windows.Data.Binding("Background") { RelativeSource = System.Windows.Data.RelativeSource.TemplatedParent });
        border.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
        border.SetBinding(Border.PaddingProperty, new System.Windows.Data.Binding("Padding") { RelativeSource = System.Windows.Data.RelativeSource.TemplatedParent });
        var cp = new FrameworkElementFactory(typeof(ContentPresenter)); cp.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Left);
        border.AppendChild(cp); t.VisualTree = border;
        var hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true }; hover.Setters.Add(new Setter(UIElement.OpacityProperty, 0.8)); t.Triggers.Add(hover);
        return t;
    }

    static UIElement Card(string title, params UIElement[] children)
    {
        var s = new StackPanel();
        foreach (var c in children) s.Children.Add(c);
        return PopoverView.Card(title, s);
    }

    static UIElement Note(string text, Brush? color = null) => Ui.Text(text, 11, color ?? Theme.Dim, wrap: true).Pad(0, 2, 0, 4);

    // ---- Umum

    void General(Panel into)
    {
        var s = _m.Settings;
        var start = new List<UIElement>
        {
            Ui.Switch("Jalankan saat login (mode senyap di background)", "Hanya ikon di System Tray, tanpa jendela. Seret-ke-Donut langsung aktif dan diam saat idle.", s.LaunchAtLogin, _m.SetLaunchAtLogin),
        };
        if (_m.LoginNote is { } n) start.Add(Note(n, Theme.Warn));
        start.Add(Ui.Switch("Buka jendela ini saat aplikasi dibuka manual", "Dibuka dari Start menu atau pintasan. Saat login tidak pernah membuka jendela.", s.OpenWindowOnManualLaunch, v => _m.Edit(x => x.OpenWindowOnManualLaunch = v)));
        start.Add(Ui.Switch("Saat jendela ditutup, tetap jalan di background", "Menutup jendela hanya menyembunyikannya; Donut tetap aktif. Matikan kalau mau menutup berarti keluar.", s.CloseWindowToTray, v => _m.Edit(x => x.CloseWindowToTray = v)));
        into.Children.Add(Card("Saat aplikasi mulai", start.ToArray()));

        into.Children.Add(Card("Hasil",
            Ui.Section("Lokasi Output", _pages.OutputFolder()),
            _pages.Level("Tingkat kompresi", Enum.GetValues<CompressLevel>().Select(e => (e.Title(), e)), s.Compress, (x, v) => x.Compress = v, PopoverView.CompressHint(s.Compress)),
            Ui.Section("Format video Remove BG", Ui.Chips(PresetInfo.Offered.Select(p => (p.Title(), p)), s.Video, v => _m.Edit(x => x.Video = v), 120), Note(s.Video.Hint())),
            _pages.Level("Ketajaman potongan", Enum.GetValues<EdgeMode>().Select(e => (e.Title(), e)), s.Edge, (x, v) => x.Edge = v, PopoverView.EdgeHint(s.Edge))));

        into.Children.Add(Card("Menu klik kanan Explorer",
            Note(_m.MenuInstalled ? "Terpasang: \"Remove BG Pro (PutaranFile)\" pada foto dan video (Windows 11: Show more options)." : "Tambahkan \"Remove BG Pro (PutaranFile)\" ke klik kanan foto dan video. Tanpa hak admin."),
            Ui.Button(_m.MenuInstalled ? "Hapus dari Menu" : "Pasang ke Menu", () => _m.SetMenu(!_m.MenuInstalled))));
    }

    // ---- Pintasan & Gestur

    void Shortcuts(Panel into)
    {
        var s = _m.Settings;
        into.Children.Add(Card("Memunculkan Donut",
            Ui.Switch("Donut muncul saat menyeret file", "Mati = tidak ada tombol yang membuka Donut. Seret ke ikon tray atau jendela ini tetap bisa.", s.DragTriggerEnabled, v => _m.Edit(x => x.DragTriggerEnabled = v)),
            Ui.Text("Tahan tombol ini sambil menyeret", 11.5).Pad(0, 6, 0, 6),
            new Border { Opacity = s.DragTriggerEnabled ? 1 : 0.5, IsEnabled = s.DragTriggerEnabled, Child = Ui.Chips(Enum.GetValues<DragModifier>().Select(d => (d.Title(), d)), s.DragModifier, v => _m.Edit(x => x.DragModifier = v), 110) },
            Note("Bentrok dengan pintasan lain? Pilih kombinasi, mis. Ctrl + Alt, atau tombol yang tidak kamu pakai.")));

        var flipRow = new List<UIElement>
        {
            Ui.Text("Tombol saat Donut terbuka", 11.5).Pad(0, 0, 0, 6),
            Ui.Chips(new[] { FlipKey.Tab, FlipKey.Space, FlipKey.E, FlipKey.None }.Select(k => (k.Title(), k)), s.FlipKey, v => _m.Edit(x => x.FlipKey = v), 110),
        };
        if (s.FlipKey == FlipKey.None) flipRow.Add(Note("Tab tidak pernah ditangkap, jadi Alt+Tab tetap mengganti jendela. Balik sisi lewat scroll."));
        flipRow.Add(Ui.Switch("Scroll untuk membalik sisi", s.FlipKey == FlipKey.None ? "Terkunci menyala: tanpa tombol flip, scroll satu-satunya cara." : "Roda mouse atau touchpad.", s.WheelFlips(), v => _m.Edit(x => x.ScrollToFlipEnabled = v), enabled: s.FlipKey != FlipKey.None));
        into.Children.Add(Card("Membalik Sisi A ↔ B", flipRow.ToArray()));

        into.Children.Add(Card("Ringkasan",
            Ui.Text(s.DragTriggerEnabled ? $"Tahan {s.DragModifier.Title()} lalu seret file dari Explorer: Donut muncul di kursor." : "Donut tidak muncul saat menyeret.", 12.5, wrap: true),
            Ui.Text($"Balik sisi: {s.FlipWays()}. Tutup: Esc.", 12, Theme.Dim, wrap: true).Pad(0, 4, 0, 0)));
        into.Children.Add(Card("Izin", Note("Windows tidak butuh izin khusus untuk ini. Donut membaca pilihan Explorer saat kamu mulai menyeret.")));
    }

    // ---- Lingkaran Donut

    static Side Other(Side s) => s == Side.A ? Side.B : Side.A;

    /// <summary>The Donut as the glass would draw it, on a busy backdrop (the real <see cref="DonutView"/>, so the preview is what the Donut looks like).</summary>
    FrameworkElement Preview(DonutCategory cat, Side side, double baseScale = 0.85)
    {
        var s = _m.Settings;
        var view = new DonutView();
        view.LoadSlices(s.Layout.Apply(cat.EditorSlices(Side.A, s), cat), s.Layout.Apply(cat.EditorSlices(Side.B, s), cat), $"Pratinjau {cat.Title()}", s);
        if (side == Side.B) view.ShowSide(Side.B);
        var k = baseScale * s.DonutSize.Scale();
        var g = new Grid { Width = 340, Height = 340, ClipToBounds = true };
        g.Children.Add(new Border { CornerRadius = new CornerRadius(18), Background = new LinearGradientBrush(new GradientStopCollection
        {
            new(Color.FromRgb(56, 97, 189), 0), new(Color.FromRgb(189, 107, 158), 0.55), new(Color.FromRgb(242, 184, 102), 1),
        }, 45) });
        var lines = new StackPanel { Margin = new Thickness(14, 12, 0, 0), IsHitTestVisible = false };
        for (var i = 0; i < 14; i++) lines.Children.Add(Ui.Text($"Laporan penjualan kuartal {i % 4 + 1}: sepatu, tas, aksesori: {1200 + i * 137} unit", 11, new SolidColorBrush(Color.FromArgb(140, 255, 255, 255))).Pad(0, 0, 0, 9));
        g.Children.Add(lines);
        g.Children.Add(new Viewbox { Width = DonutView.Size * k, Height = DonutView.Size * k, Child = view, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false });
        return new Border { Child = g, CornerRadius = new CornerRadius(18), ClipToBounds = true, Width = 340, Height = 340 };
    }

    void DonutEditor(Panel into)
    {
        var s = _m.Settings;
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(140) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(360) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 240 });

        // categories
        var cats = new StackPanel();
        cats.Children.Add(Ui.Text("Kategori", 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 0, 0, 6));
        var accent = Theme.Accent is SolidColorBrush ab ? ab.Color : Colors.DodgerBlue;
        foreach (var c in Enum.GetValues<DonutCategory>())
        {
            var cat = c; var on = _cat == cat;
            var row = new DockPanel();
            if (s.Layout.IsCustomized(cat)) { var dot = new Shapes.Ellipse { Width = 6, Height = 6, Fill = Theme.Accent, ToolTip = "Sudah diubah" }; DockPanel.SetDock(dot, Dock.Right); row.Children.Add(dot); }
            row.Children.Add(Icons.Make(cat.Symbol(), 16, on ? Theme.Accent : Theme.Text)); row.Children.Add(Ui.Text(cat.Title(), 12.5, on ? Theme.Accent : Theme.Text, on ? FontWeights.SemiBold : null).Pad(8, 0, 0, 0));
            var b = new Button { Content = row, Padding = new Thickness(8, 6, 8, 6), Margin = new Thickness(0, 0, 8, 3), BorderThickness = new Thickness(0), HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Background = on ? new SolidColorBrush(Color.FromArgb(44, accent.R, accent.G, accent.B)) : Brushes.Transparent, Cursor = System.Windows.Input.Cursors.Hand, Template = NavTemplate() };
            b.Click += (_, _) => { _cat = cat; Rebuild(); };
            cats.Children.Add(b);
        }
        grid.Children.Add(cats);

        // preview, side switch, size
        var mid = new StackPanel { HorizontalAlignment = HorizontalAlignment.Left };
        mid.Children.Add(Preview(_cat, _donutSide));
        mid.Children.Add(Ui.Segments(new[] { ("Sisi A", Side.A), ("Sisi B", Side.B) }, _donutSide, v => { _donutSide = v; Rebuild(); }).Pad(0, 10, 0, 0).Width(220));
        mid.Children.Add(SizeSlider(s).Pad(0, 12, 0, 0));
        SetColumn(mid, 1); grid.Children.Add(mid);

        // rows
        var face = s.Layout.Ordered(_cat.EditorSlices(_donutSide, s), _cat);
        var other = s.Layout.Ordered(_cat.EditorSlices(Other(_donutSide), s), _cat);
        var visible = face.Count(x => !s.Layout.IsHidden(x.Id, _cat));
        var right = new StackPanel { Margin = new Thickness(8, 0, 0, 0) };
        right.Children.Add(Ui.Text($"Sisi {(_donutSide == Side.A ? "A" : "B")} · urutan dengan panah, saklar untuk tampil", 11.5, Theme.Dim, FontWeights.SemiBold, wrap: true).Pad(0, 0, 0, 6));
        if (face.Count == 0) right.Children.Add(Ui.Text("Tidak ada pilihan di sisi ini.", 11.5, Theme.Dim));
        for (var i = 0; i < face.Count; i++)
        {
            var idx = i; var sl = face[i]; var hidden = s.Layout.IsHidden(sl.Id, _cat);
            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 2) };
            var arrows = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            arrows.Children.Add(Arrow("up", "Naikkan", idx > 0, () => Move(face, other, idx, idx - 1)));
            arrows.Children.Add(Arrow("down", "Turunkan", idx < face.Count - 1, () => Move(face, other, idx, idx + 1)));
            DockPanel.SetDock(arrows, Dock.Left); row.Children.Add(arrows);
            var ic = Icons.Make(sl.Symbol, 16, hidden ? Theme.Faint : Theme.Text); ic.Margin = new Thickness(6, 0, 8, 0); ic.VerticalAlignment = VerticalAlignment.Center; DockPanel.SetDock(ic, Dock.Left); row.Children.Add(ic);
            row.Children.Add(Ui.Switch(sl.Title, null, !hidden, v => _m.Edit(x => x.Layout.SetHidden(sl.Id, !v, _cat)), enabled: hidden || visible > 1));  // a face keeps at least one Slice
            right.Children.Add(row);
        }
        right.Children.Add(Ui.Text("Pratinjau menampilkan semua pilihan; Donut asli melewati format file itu sendiri.", 10.5, Theme.Faint, wrap: true).Pad(0, 8, 0, 8));
        var resets = new WrapPanel();
        resets.Children.Add(Ui.Button("Reset Kategori", () => _m.Edit(x => x.Layout.Reset(_cat)), enabled: s.Layout.IsCustomized(_cat)));
        resets.Children.Add(Ui.Button("Reset Semua ke Default", () => _m.Edit(x => x.Layout.ResetAll()), enabled: !s.Layout.IsDefault()));
        right.Children.Add(resets);
        SetColumn(right, 2); grid.Children.Add(right);
        into.Children.Add(grid);
    }

    Button Arrow(string icon, string tip, bool enabled, Action click)
    {
        var b = new Button { Content = Icons.Make(icon, 14, Theme.Dim), Background = Brushes.Transparent, BorderThickness = new Thickness(0), Padding = new Thickness(3), IsEnabled = enabled, Opacity = enabled ? 1 : 0.25, ToolTip = tip, Cursor = System.Windows.Input.Cursors.Hand };
        System.Windows.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => click();
        return b;
    }

    /// <summary>Swap one row with its neighbour and store the whole order (this face, then the other).</summary>
    void Move(List<Slice> face, List<Slice> other, int from, int to)
    {
        var ids = face.Select(x => x.Id).ToList();
        (ids[from], ids[to]) = (ids[to], ids[from]);
        var otherIds = other.Select(x => x.Id);
        var all = _donutSide == Side.A ? ids.Concat(otherIds) : otherIds.Concat(ids);
        _m.Edit(x => x.Layout.SetOrder(all, _cat));
    }

    /// <summary>Kecil · Normal · Besar. The window rebuilds on every change, so a drag is committed when it ends (a rebuild mid-drag would drop the thumb).</summary>
    FrameworkElement SizeSlider(AppSettings s)
    {
        var sizes = new[] { DonutSize.Kecil, DonutSize.Normal, DonutSize.Besar };
        var slider = new Slider { Minimum = 0, Maximum = 2, TickFrequency = 1, IsSnapToTickEnabled = true, Value = Array.IndexOf(sizes, s.DonutSize), Width = 300, HorizontalAlignment = HorizontalAlignment.Left };
        System.Windows.Automation.AutomationProperties.SetName(slider, "Ukuran Donut");
        void Commit() { var v = sizes[Math.Clamp((int)Math.Round(slider.Value), 0, 2)]; if (v != _m.Settings.DonutSize) _m.Edit(x => x.DonutSize = v); }
        slider.ValueChanged += (_, _) => { if (!slider.IsMouseCaptureWithin) Commit(); };  // keyboard and track clicks
        slider.AddHandler(Thumb.DragCompletedEvent, new System.Windows.Controls.Primitives.DragCompletedEventHandler((_, _) => Commit()));
        var labels = new Grid { Width = 300, HorizontalAlignment = HorizontalAlignment.Left };
        labels.Children.Add(Ui.Text("Kecil", 10.5, Theme.Faint)); labels.Children.Add(Ui.Text("Normal", 10.5, Theme.Faint).Align(HorizontalAlignment.Center)); labels.Children.Add(Ui.Text("Besar", 10.5, Theme.Faint).Align(HorizontalAlignment.Right));
        var head = new DockPanel { Width = 300, HorizontalAlignment = HorizontalAlignment.Left };
        head.Children.Add(Ui.Text(s.DonutSize.Title(), 11.5, Theme.Text, FontWeights.SemiBold).Dock(Dock.Right)); head.Children.Add(Ui.Text("Ukuran Donut", 11.5));
        return Ui.Stack(head, slider, labels);
    }

    // ---- Tampilan

    void ThemePage(Panel into)
    {
        var s = _m.Settings;
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 340 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var left = new StackPanel { Margin = new Thickness(0, 0, 18, 0) };
        left.Children.Add(Card("Mode tampilan", Ui.Chips(Enum.GetValues<AppearanceMode>().Select(a => (a.Title(), a)), s.Appearance, v => _m.Edit(x => x.Appearance = v), 90), Note("Berlaku untuk jendela, popover, dan Donut.")));
        left.Children.Add(Card("Kejernihan kaca Donut", Ui.Chips(Enum.GetValues<GlassClarity>().Select(c => (c.Title(), c)), s.GlassClarity, v => _m.Edit(x => x.GlassClarity = v), 150), Note(s.GlassClarity.Hint())));

        var swatches = new WrapPanel { Margin = new Thickness(0, 2, 0, 6) };
        foreach (var a in Enum.GetValues<AccentChoice>())
        {
            var choice = a; var on = s.Accent == choice; var rgb = choice.Rgb(!Theme.Light);
            var dot = new Shapes.Ellipse { Width = 28, Height = 28, Fill = new SolidColorBrush(Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb)), Stroke = on ? Theme.Text : Theme.Line, StrokeThickness = on ? 2.5 : 1, Margin = new Thickness(4) };
            var col = Ui.Stack(dot, Ui.Text(choice == AccentChoice.Navy ? "Navy" : choice.Title(), 10.5, on ? Theme.Text : Theme.Dim).Align(HorizontalAlignment.Center));
            var b = new Button { Content = col, Background = Brushes.Transparent, BorderThickness = new Thickness(0), Margin = new Thickness(0, 0, 8, 0), Cursor = System.Windows.Input.Cursors.Hand, ToolTip = choice.Title() };
            System.Windows.Automation.AutomationProperties.SetName(b, choice.Title());
            b.Click += (_, _) => _m.Edit(x => x.Accent = choice);
            swatches.Children.Add(b);
        }
        var sample = new StackPanel { Orientation = Orientation.Horizontal };
        sample.Children.Add(Ui.Button("Contoh Tombol", () => { }, primary: true)); sample.Children.Add(Ui.Bar(0.6).Width(90));
        left.Children.Add(Card("Warna aksen", swatches, sample));
        grid.Children.Add(left);

        var prev = Ui.Stack(Preview(DonutCategory.Foto, Side.A), Ui.Text("Pratinjau langsung", 11, Theme.Dim).Align(HorizontalAlignment.Center).Pad(0, 6, 0, 0));
        SetColumn(prev, 1); grid.Children.Add(prev);
        into.Children.Add(grid);
    }

    // ---- Engine & Tentang

    void Engines(Panel into)
    {
        var hw = new StackPanel();
        var head = new StackPanel { Orientation = Orientation.Horizontal }; head.Children.Add(Icons.Make("cpu", 18, Theme.Text)); head.Children.Add(Ui.Text(_m.Hardware.Name, 13, Theme.Text, FontWeights.SemiBold).Pad(8, 0, 0, 0));
        hw.Children.Add(head);
        foreach (var l in _m.Hardware.Lines()) hw.Children.Add(Ui.Text(l, 11.5, Theme.Dim).Pad(0, 3, 0, 0));
        hw.Children.Add(Ui.Segments(new[] { ("Otomatis (Disarankan)", DeviceMode.Auto), ("CPU saja", DeviceMode.Cpu) }, _m.Settings.Device, d => _m.Edit(x => x.Device = d)).Pad(0, 8, 0, 0));
        into.Children.Add(PopoverView.Card("Perangkat dan akselerasi", hw));
        into.Children.Add(PopoverView.Card("Paket engine", _pages.ProfilePicker()));

        if (!_m.Status.Ready || _m.SetupRunning || _m.SetupPhase is AppModel.Phase.Failed or AppModel.Phase.Cancelled) into.Children.Add(_pages.SetupCard());
        else
        {
            var rows = new StackPanel();
            foreach (var i in _m.Status.Items)
            {
                var row = new DockPanel { Margin = new Thickness(0, 0, 0, 5) };
                var ic = Icons.Make("check", 16, Theme.Ok); ic.Margin = new Thickness(0, 0, 8, 0); DockPanel.SetDock(ic, Dock.Left); row.Children.Add(ic);
                row.Children.Add(Ui.Text(i.Detail, 11, Theme.Dim).Dock(Dock.Right)); row.Children.Add(Ui.Text(i.Title, 12.5));
                rows.Children.Add(row);
            }
            into.Children.Add(PopoverView.Card("Status modul", rows));
        }
        if (_m.CanUpgradeCuda) into.Children.Add(PopoverView.Card("Akselerasi video", _pages.CudaUpgrade()));
        into.Children.Add(Ui.Card(_pages.Storage_()));

        var about = new StackPanel();
        about.Children.Add(Ui.Text($"PutaranFile v{Version}", 13, Theme.Text, FontWeights.SemiBold));
        about.Children.Add(Note("Donut di kursor untuk konversi, kompres, dan Remove BG. Semuanya jalan offline di komputermu."));
        about.Children.Add(Ui.Button("Buka GitHub", () => { try { Process.Start(new ProcessStartInfo("https://github.com/xvierpalopo/putaranfile") { UseShellExecute = true }); } catch (System.ComponentModel.Win32Exception) { } }));
        about.Children.Add(Ui.Text("Lisensi", 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 10, 0, 4));
        about.Children.Add(Note("Kode PutaranFile: MIT. Remove BG foto (BiRefNet, pymatting) dan filee: MIT. Remove BG video memakai MatAnyone, S-Lab License 1.0: hanya untuk pemakaian non-komersial."));
        into.Children.Add(PopoverView.Card("Tentang", about));
    }
}
