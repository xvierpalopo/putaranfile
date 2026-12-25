using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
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
        Title = "PutaranFile"; WindowStartupLocation = WindowStartupLocation.Manual; Place();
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

    /// <summary>In the middle of the main screen, never larger than it.</summary>
    void Place()
    {
        var wa = SystemParameters.WorkArea; var b = WindowPlacement.Centered(1100, 740, new(wa.X, wa.Y, wa.Width, wa.Height));
        MinWidth = Math.Min(940, b.Width); MinHeight = Math.Min(600, b.Height);
        Left = b.X; Top = b.Y; Width = b.Width; Height = b.Height;
    }

    public void ShowAndFocus()
    {
        var fresh = !IsVisible;
        View.Live = true;
        // it comes back where it was, unless that monitor is gone or its scale changed
        if (fresh && WindowState == WindowState.Normal && !WindowPlacement.Reachable(new(Left, Top, Width, Height),
                new(SystemParameters.VirtualScreenLeft, SystemParameters.VirtualScreenTop, SystemParameters.VirtualScreenWidth, SystemParameters.VirtualScreenHeight))) Place();
        if (fresh) { Show(); Anim.Tween(View, UIElement.OpacityProperty, 0, 1, 190); }  // one fade, then nothing runs
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }
}

enum CcPage { Home, General, Shortcuts, Donut, Theme, Engines }

/// <summary>Short, event-driven animations: each one runs once (under 250 ms) and ends. Nothing here loops, so a window that is idle or hidden costs no CPU.</summary>
static class Anim
{
    static readonly IEasingFunction Out = new CubicEase { EasingMode = EasingMode.EaseOut };

    /// <summary>Sets <paramref name="to"/> as the value and plays <paramref name="from"/> → <paramref name="to"/> over it; when the clock ends the property simply keeps <paramref name="to"/>.</summary>
    public static void Tween(IAnimatable target, DependencyProperty p, double from, double to, int ms, IEasingFunction? ease = null)
    {
        ((DependencyObject)target).SetValue(p, to);
        target.BeginAnimation(p, new DoubleAnimation(from, to, TimeSpan.FromMilliseconds(ms)) { EasingFunction = ease ?? Out, FillBehavior = FillBehavior.Stop }, HandoffBehavior.SnapshotAndReplace);  // a new tween cuts the running one: spamming never queues
    }

    public static void Cancel(IAnimatable target, DependencyProperty p, double value) { target.BeginAnimation(p, null); ((DependencyObject)target).SetValue(p, value); }
}

/// <summary>Everything on the six pages edits <see cref="AppModel.Settings"/> (saved on every change) or reuses the popover's own pieces, so the two never disagree.</summary>
sealed partial class ControlCenterView : Grid
{
    sealed record NavItem(CcPage Page, Shapes.Path Icon, TextBlock Label);

    readonly AppModel _m;
    readonly PopoverView _pages;  // the popover's page builders (setup card, queue chips…): never shown, only asked for pieces
    readonly Border _sideBorder = new() { Width = 252, BorderThickness = new Thickness(0, 0, 1, 0) };
    readonly Grid _stage = new();                                       // the six pages live here, built once and shown/hidden
    readonly Dictionary<CcPage, ScrollViewer> _hosts = new();
    readonly Dictionary<CcPage, int> _built = new();                    // model version each page was built at
    readonly Dictionary<CcPage, DonutView> _previews = new();
    readonly List<NavItem> _nav = new();
    Border? _pill; TranslateTransform? _pillMove;
    bool _live, _enter, _recording;
    int _ver;
    CcPage _building;
    DonutCategory _cat = DonutCategory.Foto;
    Side _donutSide = Side.A;

    const double NavRow = 44, NavHeight = 40;

    public CcPage Current { get; set; } = CcPage.Home;
    public event Action? Themed;

    public ControlCenterView(AppModel m)
    {
        _m = m;
        _pages = new PopoverView(m);
        Focusable = true;
        ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        SetColumn(_stage, 1);
        Children.Add(_sideBorder); Children.Add(_stage);
        PreviewKeyDown += RecordKey; LostKeyboardFocus += (_, _) => { if (_recording) StopRecording(); };
        // a model change only marks the pages stale; the visible one is rebuilt now, the others when they are next shown (a job tick never rebuilds a hidden page)
        _m.Changed += () => { _ver++; if (!_live) return; if (SideStale()) Rebuild(); else ShowPage(Current, false); };
        Rebuild();
    }

    string _sideKey = "";
    string SideKey() { var s = _m.Settings; return $"{Theme.Light}|{s.Accent}|{s.Appearance}|{s.DragTriggerEnabled}|{_m.ShowQuickSetup}"; }
    bool SideStale() => SideKey() != _sideKey;

    /// <summary>Only a visible window redraws. Showing it again reuses every page that is still current.</summary>
    public bool Live
    {
        get => _live;
        set
        {
            _live = value;
            if (!value) return;
            _pages.Owner = () => Window.GetWindow(this);
            if (Current == CcPage.Engines) _m.RefreshUsage();
            if (SideStale() || _hosts.Count == 0) Rebuild(); else ShowPage(Current, false);
            Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, PrebuildNext);
        }
    }

    static string Version => typeof(ControlCenterView).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "0.4.0";

    static string PageTitle(CcPage p) => p switch
    {
        CcPage.Home => "Beranda", CcPage.General => "Umum", CcPage.Shortcuts => "Pintasan & Gestur", CcPage.Donut => "Lingkaran Donut", CcPage.Theme => "Tampilan", _ => "Engine & Tentang",
    };
    static string PageHint(CcPage p) => p switch
    {
        CcPage.Home => "Seret file ke sini, atau langsung ke Donut dari Explorer.", CcPage.General => "Saat mulai, lokasi hasil, dan menu klik kanan.", CcPage.Shortcuts => "Tombol yang membuka dan memutar Donut.",
        CcPage.Donut => "Atur isi dan urutan irisan; coba langsung di pratinjau.", CcPage.Theme => "Mode terang atau gelap, warna aksen, dan kejernihan kaca.", _ => "Perangkat, paket engine, penyimpanan, dan info aplikasi.",
    };
    static string PageIcon(CcPage p) => p switch { CcPage.Home => "home", CcPage.General => "gear", CcPage.Shortcuts => "keyboard", CcPage.Donut => "donut", CcPage.Theme => "palette", _ => "cpu" };

    /// <summary>The whole window (theme or accent changed, or it just opened): the sidebar and every page are made again.</summary>
    public void Rebuild()
    {
        Background = Theme.Panel; Themed?.Invoke();
        _stage.Children.Clear(); _hosts.Clear(); _built.Clear(); _previews.Clear();
        BuildSide(); ShowPage(Current, false);
        if (_live) Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, PrebuildNext);
    }

    void SelectPage(CcPage page)
    {
        if (page == Current) return;
        Current = page; _enter = true;
        if (page == CcPage.Engines) _m.RefreshUsage();
        MovePill(true); StyleNav();
        ShowPage(page, true);
    }

    // ---- pages: built once, then only shown and hidden

    /// <summary>Make the page if it is missing or the model changed since it was made.</summary>
    ScrollViewer EnsureBuilt(CcPage p)
    {
        if (!_hosts.TryGetValue(p, out var host))
        {
            host = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Visibility = Visibility.Collapsed, RenderTransform = new TranslateTransform() };
            _hosts[p] = host; _stage.Children.Add(host); _built[p] = -1;
        }
        if (_built[p] != _ver) { BuildPage(p, host); _built[p] = _ver; }
        return host;
    }

    /// <summary>Force the page to be made again the next time it is shown (its own controls changed what it must look like).</summary>
    void Invalidate(CcPage p) { if (_built.ContainsKey(p)) _built[p] = -1; }

    void ShowPage(CcPage page, bool animate)
    {
        var host = EnsureBuilt(page);
        foreach (var (p, h) in _hosts)
            if (p != page && h.Visibility == Visibility.Visible) { Anim.Cancel(h, UIElement.OpacityProperty, 1); Anim.Cancel((TranslateTransform)h.RenderTransform, TranslateTransform.YProperty, 0); h.Visibility = Visibility.Collapsed; }  // hidden pages take no layout and no rendering
        if (host.Visibility != Visibility.Visible)
        {
            host.Visibility = Visibility.Visible;
            if (animate)
            {   // 130 ms fade and 8 px rise; SnapshotAndReplace makes a fast click cut the previous one instead of queueing
                Anim.Tween(host, UIElement.OpacityProperty, 0, 1, 130);
                Anim.Tween((TranslateTransform)host.RenderTransform, TranslateTransform.YProperty, 8, 0, 130);
            }
        }
        if (_enter && _previews.TryGetValue(page, out var v)) v.Appear();
        _enter = false;
    }

    /// <summary>While the window is idle, make the pages that have never been shown, one per idle turn, so the first click on a tab is as fast as the tenth.</summary>
    void PrebuildNext()
    {
        if (!_live) return;
        var next = Enum.GetValues<CcPage>().FirstOrDefault(p => !_hosts.ContainsKey(p), (CcPage)(-1));
        if (!Enum.IsDefined(next)) return;
        EnsureBuilt(next);
        Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, PrebuildNext);
    }

    // ---- sidebar

    void BuildSide()
    {
        _sideBorder.Background = Theme.Card; _sideBorder.BorderBrush = Theme.Line;
        _sideKey = SideKey();
        var dock = new DockPanel { Margin = new Thickness(14, 22, 14, 14), LastChildFill = true };

        // header: logo, name, tagline, live status
        var head = new StackPanel();
        var brand = new DockPanel();
        var logo = Brand.Logo(46); logo.Margin = new Thickness(0, 0, 12, 0); DockPanel.SetDock(logo, Dock.Left); brand.Children.Add(logo);
        brand.Children.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { Ui.Text("PutaranFile", 17, Theme.Text, FontWeights.SemiBold), Ui.Text("Seret, lepas, beres.", 11.5, Theme.Dim) } });
        head.Children.Add(brand);
        head.Margin = new Thickness(0, 0, 0, 22);
        DockPanel.SetDock(head, Dock.Top); dock.Children.Add(head);

        // footer: version and the quick "Uji Donut"
        var foot = new StackPanel { Margin = new Thickness(0, 10, 0, 0) };
        foot.Children.Add(new Shapes.Rectangle { Height = 1, Fill = Theme.Line, Margin = new Thickness(0, 0, 0, 12) });
        var row = new DockPanel();
        var test = new Button { Background = Theme.Accent, BorderThickness = new Thickness(0), Padding = new Thickness(11, 6, 11, 6), Cursor = System.Windows.Input.Cursors.Hand, ToolTip = "Tampilkan Donut interaktif di kursor, tanpa menyeret file" };
        test.Content = new StackPanel { Orientation = Orientation.Horizontal, Children = { Icons.Make("donut", 15, Theme.OnAccent, 1.8), Ui.Text("Uji Donut", 12, Theme.OnAccent, FontWeights.SemiBold).Pad(6, 0, 0, 0) } };
        test.Click += (_, _) => _m.TestDonut();
        System.Windows.Automation.AutomationProperties.SetName(test, "Uji Donut");
        DockPanel.SetDock(test, Dock.Right); row.Children.Add(test);
        row.Children.Add(Ui.Text($"v{Version}", 11, Theme.Faint).Align(HorizontalAlignment.Left).Pad(2, 0, 0, 0).Center());
        foot.Children.Add(row);
        DockPanel.SetDock(foot, Dock.Bottom); dock.Children.Add(foot);

        // navigation: one pill that slides to the active row
        _nav.Clear();
        var navGrid = new Grid { VerticalAlignment = VerticalAlignment.Top };
        var accent = ((SolidColorBrush)Theme.Accent).Color;
        _pillMove = new TranslateTransform();
        _pill = new Border { Height = NavHeight, VerticalAlignment = VerticalAlignment.Top, CornerRadius = new CornerRadius(10), Background = new SolidColorBrush(Color.FromArgb(40, accent.R, accent.G, accent.B)), RenderTransform = _pillMove, IsHitTestVisible = false };
        _pill.Child = new Border { Width = 3, Height = 18, CornerRadius = new CornerRadius(2), Background = Theme.Accent, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 0, 0) };
        navGrid.Children.Add(_pill);
        var list = new StackPanel();
        foreach (var p in Enum.GetValues<CcPage>())
        {
            var page = p;
            var icon = (Shapes.Path)((Viewbox)Icons.Make(PageIcon(page), 18, Theme.Text)).Child; var vb = (Viewbox)icon.Parent;
            var label = Ui.Text(PageTitle(page), 13, Theme.Text);
            var content = new StackPanel { Orientation = Orientation.Horizontal, Children = { vb, label.Pad(12, 0, 0, 0) } };
            var b = new Button { Content = content, Height = NavHeight, Margin = new Thickness(0, 0, 0, NavRow - NavHeight), Padding = new Thickness(14, 0, 12, 0), HorizontalContentAlignment = HorizontalAlignment.Left, VerticalContentAlignment = VerticalAlignment.Center,
                Background = Brushes.Transparent, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand };
            System.Windows.Automation.AutomationProperties.SetName(b, PageTitle(page));
            b.Click += (_, _) => SelectPage(page);
            list.Children.Add(b); _nav.Add(new NavItem(page, icon, label));
        }
        navGrid.Children.Add(list);
        dock.Children.Add(navGrid);
        _sideBorder.Child = dock;
        MovePill(false); StyleNav();
    }

    void MovePill(bool animate)
    {
        if (_pillMove is null) return;
        var y = Array.IndexOf(Enum.GetValues<CcPage>(), Current) * NavRow;
        if (animate) Anim.Tween(_pillMove, TranslateTransform.YProperty, _pillMove.Y, y, 210); else _pillMove.Y = y;
    }

    void StyleNav()
    {
        foreach (var n in _nav)
        {
            var on = n.Page == Current;
            n.Icon.Stroke = on ? Theme.Accent : Theme.Text; n.Label.Foreground = on ? Theme.Accent : Theme.Text; n.Label.FontWeight = on ? FontWeights.SemiBold : FontWeights.Normal;
        }
    }

    // ---- content

    void BuildPage(CcPage page, ScrollViewer host)
    {
        _building = page; _previews.Remove(page);
        var content = new StackPanel { Margin = new Thickness(34, 28, 34, 34), MaxWidth = page switch { CcPage.Home => 800, CcPage.Donut or CcPage.Theme => 900, _ => 720 }, HorizontalAlignment = HorizontalAlignment.Left };
        if (_m.ShowQuickSetup)  // first run: the Quick Setup is the whole window
        {
            content.MaxWidth = 440; content.HorizontalAlignment = HorizontalAlignment.Center;
            content.Children.Add(_pages.QuickSetup());
        }
        else
        {
            content.Children.Add(Ui.Text(PageTitle(page), 25, Theme.Text, FontWeights.SemiBold));
            content.Children.Add(Ui.Text(PageHint(page), 12.5, Theme.Dim, wrap: true).Pad(0, 3, 0, 20));
            switch (page)
            {
                case CcPage.Home: Home(content); break;
                case CcPage.General: General(content); break;
                case CcPage.Shortcuts: Gestures(content); break;
                case CcPage.Donut: DonutEditor(content); break;
                case CcPage.Theme: ThemePage(content); break;
                default: Engines(content); break;
            }
        }
        var offset = host.VerticalOffset;
        host.Content = content;
        if (offset > 0) { host.UpdateLayout(); host.ScrollToVerticalOffset(offset); }  // a rebuild while the page is open keeps its scroll position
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

    // ---- Lingkaran Donut

    static Side Other(Side s) => s == Side.A ? Side.B : Side.A;

    /// <summary>The Donut as the glass would draw it, on a busy backdrop (the real <see cref="DonutView"/>, so the preview is what the Donut looks like).</summary>
    FrameworkElement Preview(DonutCategory cat, Side side, double baseScale = 0.85)
    {
        var s = _m.Settings;
        var view = new DonutView(); _previews[_building] = view;
        view.LoadSlices(s.Layout.Apply(cat.EditorSlices(Side.A, s), cat), s.Layout.Apply(cat.EditorSlices(Side.B, s), cat), $"Pratinjau {cat.Title()}", s);
        if (side == Side.B) view.ShowSide(Side.B);
        var k = baseScale * s.DonutSize.Scale();
        var g = new Grid { Width = 340, Height = 340, ClipToBounds = true };
        g.Children.Add(new Border { CornerRadius = new CornerRadius(18), Background = new LinearGradientBrush(new GradientStopCollection
        {
            new(Color.FromRgb(56, 97, 189), 0), new(Color.FromRgb(189, 107, 158), 0.55), new(Color.FromRgb(242, 184, 102), 1),
        }, 45) });
        var lines = new StackPanel { Margin = new Thickness(0, 12, 0, 0), IsHitTestVisible = false };
        const string Mark = "Evans Kano · xvierpalopo";
        for (var i = 0; i < 14; i++)   // the name, repeated and staggered: a busy backdrop to judge contrast and the frosted glass
        {
            var t = Ui.Text(string.Join("     ", Enumerable.Repeat(Mark, 4)), 12, new SolidColorBrush(Color.FromArgb(150, 255, 255, 255)), FontWeights.Medium);
            t.TextTrimming = TextTrimming.None; t.Margin = new Thickness(i % 2 == 0 ? 10 : -110, 0, 0, 10);
            lines.Children.Add(t);
        }
        g.Children.Add(lines);
        g.Children.Add(new Viewbox { Width = DonutView.Size * k, Height = DonutView.Size * k, Child = view, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });  // live: hover lights a Slice and names it
        return new Border { Child = g, CornerRadius = new CornerRadius(18), ClipToBounds = true, Width = 340, Height = 340 };
    }

    void DonutEditor(Panel into)
    {
        var s = _m.Settings;
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(360) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 240 });

        // categories: a row of chips above the preview
        var cats = new WrapPanel { Margin = new Thickness(0, 0, 0, 14) };
        var accent = ((SolidColorBrush)Theme.Accent).Color;
        foreach (var c in Enum.GetValues<DonutCategory>())
        {
            var cat = c; var on = _cat == cat;
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(Icons.Make(cat.Symbol(), 16, on ? Theme.Accent : Theme.Text)); row.Children.Add(Ui.Text(cat.Title(), 12.5, on ? Theme.Accent : Theme.Text, on ? FontWeights.SemiBold : null).Pad(8, 0, 0, 0));
            if (s.Layout.IsCustomized(cat)) row.Children.Add(new Shapes.Ellipse { Width = 6, Height = 6, Fill = Theme.Accent, ToolTip = "Sudah diubah", Margin = new Thickness(7, 0, 0, 0) });
            var b = new Button { Content = row, Padding = new Thickness(12, 7, 12, 7), Margin = new Thickness(0, 0, 8, 0), BorderThickness = new Thickness(1), BorderBrush = on ? Theme.Accent : Theme.Line,
                Background = on ? new SolidColorBrush(Color.FromArgb(40, accent.R, accent.G, accent.B)) : Theme.Card, Cursor = System.Windows.Input.Cursors.Hand };
            b.Click += (_, _) => { _cat = cat; _enter = true; Invalidate(CcPage.Donut); ShowPage(CcPage.Donut, false); };
            cats.Children.Add(b);
        }
        into.Children.Add(cats);

        // preview, side switch, size. The side switch turns the Donut in place (the same flip as the real one) and only refills the list on the right.
        var right = new StackPanel { Margin = new Thickness(10, 0, 0, 0) };
        var mid = new StackPanel { HorizontalAlignment = HorizontalAlignment.Left };
        mid.Children.Add(Preview(_cat, _donutSide));
        var sideHost = new ContentControl { Width = 230, HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 12, 0, 0) };
        void DrawSide() => sideHost.Content = Ui.Segments(new[] { ("Sisi A", Side.A), ("Sisi B", Side.B) }, _donutSide, v =>
        {
            if (v == _donutSide) return;
            _donutSide = v; if (_previews.TryGetValue(CcPage.Donut, out var pv)) pv.Flip(); DrawSide(); FillRows(right);
        });
        DrawSide();
        mid.Children.Add(sideHost);
        mid.Children.Add(Ui.Text("Arahkan kursor ke irisan untuk menyorotnya.", 11, Theme.Faint).Pad(0, 8, 0, 0));
        mid.Children.Add(SizeSlider(s).Pad(0, 14, 0, 0));
        grid.Children.Add(mid);

        FillRows(right);
        SetColumn(right, 1); grid.Children.Add(right);
        into.Children.Add(grid);
    }

    /// <summary>The Slice rows of the current face: order with the arrows, a switch to show or hide.</summary>
    void FillRows(StackPanel right)
    {
        var s = _m.Settings;
        right.Children.Clear();
        var face = s.Layout.Ordered(_cat.EditorSlices(_donutSide, s), _cat);
        var other = s.Layout.Ordered(_cat.EditorSlices(Other(_donutSide), s), _cat);
        var visible = face.Count(x => !s.Layout.IsHidden(x.Id, _cat));
        right.Children.Add(Ui.Text($"Sisi {(_donutSide == Side.A ? "A" : "B")} · urutan dengan panah, saklar untuk tampil", 11.5, Theme.Dim, FontWeights.SemiBold, wrap: true).Pad(0, 0, 0, 8));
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
        var slider = new Slider { Minimum = 0, Maximum = 2, TickFrequency = 1, IsSnapToTickEnabled = true, Value = Array.IndexOf(sizes, s.DonutSize), Width = 300, HorizontalAlignment = HorizontalAlignment.Left, Foreground = Theme.Accent };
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
        var ident = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        var big = Brand.Logo(56); big.Margin = new Thickness(0, 0, 14, 0); DockPanel.SetDock(big, Dock.Left); ident.Children.Add(big);
        ident.Children.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { Ui.Text("PutaranFile", 17, Theme.Text, FontWeights.SemiBold), Ui.Text($"Versi {Version} · Seret, lepas, beres.", 11.5, Theme.Dim) } });
        about.Children.Add(ident);
        about.Children.Add(Note("Donut di kursor untuk konversi, kompres, dan Remove BG. Semuanya jalan offline di komputermu."));
        about.Children.Add(Ui.Button("Buka GitHub", () => { try { Process.Start(new ProcessStartInfo("https://github.com/xvierpalopo/putaranfile") { UseShellExecute = true }); } catch (System.ComponentModel.Win32Exception) { } }));
        about.Children.Add(Ui.Text("Lisensi", 11.5, Theme.Dim, FontWeights.SemiBold).Pad(0, 10, 0, 4));
        about.Children.Add(Note("Kode PutaranFile: MIT. Remove BG foto (BiRefNet, pymatting) dan filee: MIT. Remove BG video memakai MatAnyone, S-Lab License 1.0: hanya untuk pemakaian non-komersial."));
        into.Children.Add(PopoverView.Card("Tentang", about));
    }
}
