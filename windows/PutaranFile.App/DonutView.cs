using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Media.Effects;
using PutaranFile.Core;
using Shapes = System.Windows.Shapes;

namespace PutaranFile.App;

/// <summary>The Donut: a ring of Slices around a clean hole, drawn as near-clear glass (body alpha ~0.06) with a thin specular rim that leans toward the cursor, and a caption pill under the ring.
/// Pure WPF vectors: nothing runs while it is idle (no timers, no render loop; animations are storyboards that end).</summary>
sealed class DonutView : Canvas
{
    public const double Size = DonutGeometry.Size, CenterX = Size / 2, CenterY = 150;
    const double Gap = 3, Corner = 9;

    public event Action<Slice, string[]?>? Chosen;  // the files that were actually dropped (null: chosen without a drop)
    List<Slice> _a = new(), _b = new();
    Side _side = Side.A;
    AppSettings _s = new();
    string _caption = "";
    int? _hover;
    Point _cursor = new(CenterX, CenterY);
    readonly TextBlock _captionText, _hintText;
    readonly Border _captionPill;
    readonly ScaleTransform _flip = new(1, 1);
    readonly List<Shapes.Path> _bodies = new(), _rims = new();
    BitmapSource? _backdrop;   // the desktop behind the ring, captured once when the Donut opens
    Canvas? _glass;

    public DonutView()
    {
        Width = Height = Size; Background = null; AllowDrop = true;
        RenderTransform = _flip; RenderTransformOrigin = new Point(0.5, 0.5);
        _captionText = Ui.Text("", 12.5, Brushes.White, FontWeights.SemiBold);
        _captionText.TextAlignment = TextAlignment.Center;
        _hintText = Ui.Text("", 10, Brushes.White); _hintText.TextAlignment = TextAlignment.Center; _hintText.Visibility = Visibility.Collapsed;
        _captionPill = new Border { Child = Ui.Stack(_captionText, _hintText), CornerRadius = new CornerRadius(12), Padding = new Thickness(11, 4, 11, 4), BorderThickness = new Thickness(1), IsHitTestVisible = false };
        StyleCaption();
        DragOver += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); };
        MouseMove += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); };
    }

    // Light mode: dark ink with a white halo and a dark hairline on every slice (white-on-light vanished in v0.2.0); dark mode keeps white ink with a black halo.
    // The bodies stay near-clear in both: the glass is never made opaque to get contrast.
    // v0.4.0 contrast pass. The glass stays clear (no opaque panel anywhere), but dark ink on a light desktop needs a lighter ground than the old dark tint gave it, and the text that
    // shows through the clear glass must not run through a label: a soft radial scrim sits under each label, and every slice edge is a dark hairline over a white one
    // (one of the two always contrasts, whatever is behind). "Seimbang" turns each of these up one notch.
    bool Firm => _s.GlassClarity == GlassClarity.Seimbang;
    static Color Ink => Theme.Light ? Color.FromRgb(16, 18, 26) : Colors.White;
    static Color Halo => Theme.Light ? Colors.White : Colors.Black;
    static Color AccentColor => Theme.Accent is SolidColorBrush b ? b.Color : Colors.DodgerBlue;
    Brush BodyFill(bool hover)
    {
        if (hover) { var c = AccentColor; return new SolidColorBrush(Color.FromArgb(Theme.Light ? (byte)120 : (byte)110, c.R, c.G, c.B)); }
        return new SolidColorBrush(Theme.Light ? Color.FromArgb(Firm ? (byte)120 : (byte)64, 255, 255, 255) : Color.FromArgb(Firm ? (byte)100 : (byte)15, Firm ? (byte)0 : (byte)255, Firm ? (byte)0 : (byte)255, Firm ? (byte)0 : (byte)255));
    }
    Brush Scrim() => new RadialGradientBrush(
        Theme.Light ? Color.FromArgb(Firm ? (byte)225 : (byte)185, 255, 255, 255) : Color.FromArgb(Firm ? (byte)170 : (byte)105, 0, 0, 0), Colors.Transparent) { RadiusX = 0.5, RadiusY = 0.5 };
    DropShadowEffect HaloEffect() => new() { Color = Halo, BlurRadius = Theme.Light ? 6 : 4, ShadowDepth = 0, Opacity = Theme.Light ? 1.0 : (Firm ? 0.9 : 0.65) };

    void StyleCaption()
    {
        _captionText.Foreground = new SolidColorBrush(Ink);
        _captionText.Effect = HaloEffect();
        _hintText.Foreground = new SolidColorBrush(Theme.Light ? Color.FromRgb(60, 62, 72) : Color.FromRgb(214, 216, 224));
        _captionPill.Background = new SolidColorBrush(Theme.Light ? Color.FromArgb(Firm ? (byte)200 : (byte)150, 255, 255, 255) : Color.FromArgb(Firm ? (byte)140 : (byte)80, 0, 0, 0));
        _captionPill.BorderBrush = new SolidColorBrush(Theme.Light ? Color.FromArgb(120, 16, 18, 26) : Color.FromArgb(70, 255, 255, 255));
    }

    /// <summary>The pixels behind the ring (null: none, then only the translucent tint shows). Blurred and clipped to the ring when the faces are built.</summary>
    public void SetBackdrop(BitmapSource? bmp) { _backdrop = bmp; if (_bodies.Count > 0 || _glass is not null) Rebuild(); }

    /// <summary>Index of the Slice under a point in ring units, by geometry (slice i is centred at 2π·i/n clockwise from the top): null for the hole, a gap or outside.
    /// Not a visual hit-test: the icons and labels sit on top of each Slice and would be hit instead.</summary>
    int? IndexAt(Point p)
    {
        var n = SliceCount; if (n == 0) return null;
        var (rin, rout) = DonutGeometry.Radii(n);
        double dx = p.X - CenterX, dy = p.Y - CenterY, r = Math.Sqrt(dx * dx + dy * dy);
        if (r < rin || r > rout) return null;
        var ang = Math.Atan2(dx, -dy); if (ang < 0) ang += 2 * Math.PI;
        if (n == 1) return 0;
        var step = 2 * Math.PI / n; var i = (int)Math.Round(ang / step) % n;
        // the gap between neighbours stays a gap: stay within the slice's half width minus a little
        var off = Math.Abs(ang - i * step); if (off > Math.PI) off = 2 * Math.PI - off;
        return off <= step / 2 - Math.Min(0.02, step / 8) ? i : null;
    }

    /// <summary>The Slice under a point in ring units (null: a gap, the hole or outside).</summary>
    public Slice? SliceAt(Point p) => IndexAt(p) is { } i ? (_side == Side.A ? _a : _b)[i] : null;
    /// <summary>Light the Slice under the point (the pointer of a button drag that delivers no mouse events to the window).</summary>
    public void HoverAt(Point p) => SetHover(IndexAt(p));
    /// <summary>Is the point on the ring or the caption (what a click must not dismiss)?</summary>
    public bool Covers(Point p)
    {
        var (rin, rout) = DonutGeometry.Radii(Math.Max(SliceCount, 1)); var d = Math.Sqrt((p.X - CenterX) * (p.X - CenterX) + (p.Y - CenterY) * (p.Y - CenterY));
        return d <= rout + 4 || new Rect(GetLeft(_captionPill), GetTop(_captionPill), _captionPill.DesiredSize.Width, _captionPill.DesiredSize.Height).Contains(p);
    }

    public Side CurrentSide => _side;
    public int SliceCount => (_side == Side.A ? _a : _b).Count;
    public bool HasSlices => _a.Count + _b.Count > 0;

    /// <summary>Plan both faces for <paramref name="files"/>; false = nothing this app can do with them, so no Donut.</summary>
    public bool Load(IReadOnlyList<string> files, AppSettings s, RemoveBgAccess? access = null)
    {
        var cls = SlicePlanner.PrimaryClass(files);
        return LoadSlices(SlicePlanner.Slices(Side.A, files, s, access), SlicePlanner.Slices(Side.B, files, s, access),
            files.Count == 1 ? Path.GetFileName(files[0].TrimEnd('\\', '/')) : $"{files.Count} {(cls?.Noun() ?? "file")}", s);
    }

    /// <summary>Both faces given directly (the Control Center's live preview); <see cref="Load"/> plans them from files.</summary>
    public bool LoadSlices(List<Slice> a, List<Slice> b, string caption, AppSettings s)
    {
        _s = s; _a = a; _b = b; _caption = caption;
        _side = s.StartSide == Side.B && b.Count > 0 ? Side.B : Side.A; _hover = null; _flip.ScaleX = 1;
        StyleCaption();
        Rebuild();
        return HasSlices;
    }

    void Rebuild()
    {
        Children.Clear(); _bodies.Clear(); _rims.Clear(); _glass = null;
        var slices = _side == Side.A ? _a : _b;
        var n = slices.Count;
        if (_backdrop is not null) { _glass = BuildGlass(); Children.Add(_glass); }
        Children.Add(Ground(DonutGeometry.Radii(Math.Max(n, 1)).Outer));
        if (n == 0)
        {   // nothing known about the drag yet (Explorer did not say): a bare ring that fills with Slices the moment a file is dragged over it
            var (pin, pout) = DonutGeometry.Radii(1);
            var ring = new CombinedGeometry(GeometryCombineMode.Exclude, new EllipseGeometry(new Point(CenterX, CenterY), pout - 1.5, pout - 1.5), new EllipseGeometry(new Point(CenterX, CenterY), pin + 1.5, pin + 1.5)); ring.Freeze();
            Children.Add(new Shapes.Path { Data = ring, Fill = BodyFill(false), Stroke = RimBrush(), StrokeThickness = 1.4 });
            Children.Add(_captionPill); PlaceCaption(); return;
        }
        var (rin, rout) = DonutGeometry.Radii(n);
        var labels = new List<UIElement>();  // drawn after every body, so no neighbouring slice's tint ever sits on top of a label
        for (var i = 0; i < n; i++)
        {
            var s = slices[i]; var idx = i;
            var geo = SectorGeometry(i, n, rin, rout);
            if (Theme.Light) Children.Add(new Shapes.Path { Data = geo, Stroke = new SolidColorBrush(Color.FromArgb(Firm ? (byte)230 : (byte)185, 255, 255, 255)), StrokeThickness = 3.4, IsHitTestVisible = false });  // white under the dark hairline
            var body = new Shapes.Path { Data = geo, Fill = BodyFill(false), Tag = s };  // translucent: the glass stays clear
            if (Theme.Light) { body.Stroke = new SolidColorBrush(Color.FromArgb(205, 16, 18, 26)); body.StrokeThickness = 1.2; }  // the separator that white rims cannot give on a light desktop
            var rim = new Shapes.Path { Data = geo, Stroke = RimBrush(), StrokeThickness = Theme.Light ? 1.6 : 1.1, IsHitTestVisible = false };
            body.MouseEnter += (_, _) => SetHover(idx); body.MouseLeave += (_, _) => SetHover(null);
            body.DragEnter += (_, e) => { SetHover(idx); e.Effects = DragDropEffects.Copy; e.Handled = true; };
            body.DragOver += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); e.Effects = DragDropEffects.Copy; e.Handled = true; };
            body.DragLeave += (_, _) => SetHover(null);
            body.Drop += (_, e) => { Ui.TakeCopy(e); Chosen?.Invoke(s, e.Data.GetData(DataFormats.FileDrop) as string[]); };
            body.MouseLeftButtonUp += (_, _) => Chosen?.Invoke(s, null);
            _bodies.Add(body); _rims.Add(rim);
            Children.Add(body); Children.Add(rim);

            var mid = (rin + rout) / 2; var ang = n == 1 ? 0 : 2 * Math.PI * i / n;
            var mx = CenterX + mid * Math.Sin(ang); var my = CenterY - mid * Math.Cos(ang);
            var scrim = new Shapes.Ellipse { Width = 96, Height = 62, Fill = Scrim(), IsHitTestVisible = false };
            SetLeft(scrim, mx - 48); SetTop(scrim, my - 31 + 2);
            labels.Add(scrim);
            var label = new StackPanel { Width = 72, IsHitTestVisible = false, Effect = HaloEffect() };
            var icon = Icons.Make(s.Symbol, 22, new SolidColorBrush(Ink), Theme.Light ? 2.0 : 1.7); icon.HorizontalAlignment = HorizontalAlignment.Center;
            label.Children.Add(icon);
            var t = Ui.Text(s.Title, 10.5, new SolidColorBrush(Ink), Theme.Light ? FontWeights.Bold : FontWeights.SemiBold); t.TextAlignment = TextAlignment.Center; t.HorizontalAlignment = HorizontalAlignment.Center; t.Margin = new Thickness(0, 2, 0, 0);
            label.Children.Add(t);
            SetLeft(label, mx - 36); SetTop(label, my - 17);
            labels.Add(label);
        }
        foreach (var l in labels) Children.Add(l);
        _captionText.Text = _caption;
        var hint = _b.Count == 0 ? "" : $"Sisi {(_side == Side.A ? "A" : "B")} · {_s.FlipWays()}: sisi {(_side == Side.A ? "B" : "A")}";
        _hintText.Text = hint; _hintText.Visibility = hint.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        Children.Add(_captionPill); PlaceCaption();
        UpdateRim();
    }

    /// <summary>An all but invisible disc under the Slices. A fully clear pixel of a layered window belongs to whatever is below it, so without this a file let go in the hole landed in Explorer (with Shift held: a move
    /// into the folder under the pointer). Now the hole and the gaps mean "no thanks". It also makes the drag enter the window the moment the Donut opens, so the real file list arrives at once.</summary>
    static Shapes.Ellipse Ground(double rout)
    {
        var g = new Shapes.Ellipse { Width = 2 * rout, Height = 2 * rout, Fill = new SolidColorBrush(Color.FromArgb(1, 128, 128, 128)) };
        SetLeft(g, CenterX - rout); SetTop(g, CenterY - rout);
        DragEventHandler no = (_, e) => { e.Effects = DragDropEffects.None; e.Handled = true; };
        g.DragEnter += no; g.DragOver += no; g.Drop += no;
        return g;
    }

    /// <summary>Frosted glass: the captured desktop, blurred, with a thin tint, shown only inside the ring and the caption pill (everything else stays 100% clear).</summary>
    Canvas BuildGlass()
    {
        var c = new Canvas { Width = Size, Height = Size, IsHitTestVisible = false };
        c.Children.Add(new Image { Source = _backdrop, Width = Size, Height = Size, Stretch = Stretch.Fill, Effect = new BlurEffect { Radius = 22, KernelType = KernelType.Gaussian, RenderingBias = RenderingBias.Quality } });
        var tint = Theme.Light ? Color.FromArgb(Firm ? (byte)120 : (byte)62, 255, 255, 255) : Color.FromArgb(Firm ? (byte)130 : (byte)58, 8, 10, 16);
        c.Children.Add(new Shapes.Rectangle { Width = Size, Height = Size, Fill = new SolidColorBrush(tint) });
        return c;
    }

    void UpdateGlassClip()
    {
        if (_glass is null) return;
        var (rin, rout) = DonutGeometry.Radii(Math.Max(SliceCount, 1));
        Geometry g = new CombinedGeometry(GeometryCombineMode.Exclude, new EllipseGeometry(new Point(CenterX, CenterY), rout, rout), new EllipseGeometry(new Point(CenterX, CenterY), rin, rin));
        g = new CombinedGeometry(GeometryCombineMode.Union, g, new RectangleGeometry(new Rect(GetLeft(_captionPill), GetTop(_captionPill), _captionPill.DesiredSize.Width, _captionPill.DesiredSize.Height), 12, 12));
        g.Freeze(); _glass.Clip = g;
    }

    void PlaceCaption()
    {
        _captionPill.Measure(new Size(Size, 64));
        SetLeft(_captionPill, CenterX - _captionPill.DesiredSize.Width / 2);
        SetTop(_captionPill, Math.Min(Size - _captionPill.DesiredSize.Height - 2, CenterY + DonutGeometry.Radii(Math.Max(SliceCount, 1)).Outer + 12));
        UpdateGlassClip();
    }

    static Brush RimBrush() => Theme.Light
        ? new LinearGradientBrush(Color.FromArgb(235, 16, 18, 26), Color.FromArgb(110, 16, 18, 26), 45)
        : new LinearGradientBrush(Color.FromArgb(235, 255, 255, 255), Color.FromArgb(40, 255, 255, 255), 45);

    /// <summary>The specular highlight of every Slice's rim leans toward the cursor: bright on the edge that faces it, faint on the far side.</summary>
    void UpdateRim()
    {
        var slices = _bodies.Count;
        for (var i = 0; i < slices; i++)
        {
            var n = slices; var ang = n == 1 ? 0 : 2 * Math.PI * i / n; var (rin, rout) = DonutGeometry.Radii(n);
            var mid = (rin + rout) / 2;
            var cx = CenterX + mid * Math.Sin(ang); var cy = CenterY - mid * Math.Cos(ang);
            var dx = _cursor.X - cx; var dy = _cursor.Y - cy; var len = Math.Max(Math.Sqrt(dx * dx + dy * dy), 1);
            var nx = dx / len * 0.5; var ny = dy / len * 0.5;
            var (far, near) = Theme.Light ? (Color.FromArgb(110, 16, 18, 26), Color.FromArgb(245, 16, 18, 26)) : (Color.FromArgb(40, 255, 255, 255), Color.FromArgb(240, 255, 255, 255));
            _rims[i].Stroke = new LinearGradientBrush(far, near, new Point(0.5 - nx, 0.5 - ny), new Point(0.5 + nx, 0.5 + ny)) { MappingMode = BrushMappingMode.RelativeToBoundingBox };
        }
    }

    void SetHover(int? i)
    {
        if (_hover == i) return;
        if (_hover is { } old && old < _bodies.Count) _bodies[old].Fill = BodyFill(false);
        _hover = i;
        if (i is { } h && h < _bodies.Count)
        {
            _bodies[h].Fill = BodyFill(true);
            var s = (_side == Side.A ? _a : _b)[h];
            _captionText.Text = s.Detail is { } d ? $"{s.Title} · {d}" : s.Title;
        }
        else _captionText.Text = _caption;
        PlaceCaption();
    }

    /// <summary>Jump to a face without animating (screenshots, tests).</summary>
    public void ShowSide(Side side) { _side = side; _hover = null; Rebuild(); }

    /// <summary>The other face of the Donut (Tab / scroll wheel): the ring turns edge-on, swaps, and turns back.</summary>
    public void Flip()
    {
        if (_b.Count == 0 || SliceCount == 0 && _side == Side.A && _b.Count == 0) return;
        var half = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(110)) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn } };
        half.Completed += (_, _) =>
        {
            _side = _side == Side.A ? Side.B : Side.A; _hover = null; Rebuild();
            _flip.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(190)) { EasingFunction = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.35 }, FillBehavior = FillBehavior.Stop });
            _flip.ScaleX = 1;
        };
        _flip.BeginAnimation(ScaleTransform.ScaleXProperty, half);
    }

    /// <summary>Appear: scale up from 0.86 with a little overshoot. The animation ends by itself; nothing keeps running afterwards.</summary>
    public void Appear()
    {
        var sc = new ScaleTransform(0.88, 0.88, CenterX, CenterY);
        var group = new TransformGroup(); group.Children.Add(_flip); group.Children.Add(sc);
        RenderTransform = group;
        var anim = new DoubleAnimation(0.88, 1, TimeSpan.FromMilliseconds(220)) { EasingFunction = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.4 } };
        anim.Completed += (_, _) => RenderTransform = _flip;
        sc.BeginAnimation(ScaleTransform.ScaleXProperty, anim); sc.BeginAnimation(ScaleTransform.ScaleYProperty, anim);
        BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(140)) { FillBehavior = FillBehavior.Stop });
    }

    /// <summary>Annular sector of slice <paramref name="i"/> of <paramref name="n"/> with rounded corners and a constant gap to its neighbours.
    /// Built inset by Corner + Gap/2 (straight edges parallel to the slice's centre lines, like the macOS shader's distance field), then expanded by Corner with a round pen.</summary>
    static Geometry SectorGeometry(int i, int n, double rin, double rout)
    {
        if (n == 1)
        {
            var ring = new CombinedGeometry(GeometryCombineMode.Exclude, new EllipseGeometry(new Point(CenterX, CenterY), rout - 1.5, rout - 1.5), new EllipseGeometry(new Point(CenterX, CenterY), rin + 1.5, rin + 1.5));
            ring.Freeze(); return ring;
        }
        var d = Corner + Gap / 2; double r0 = rin + Corner, r1 = rout - Corner;
        var half = Math.PI / n; var centre = 2 * Math.PI * i / n;
        double Phi(double r) => half - Math.Asin(Math.Min(d / r, 1));  // angular half-width of the inset slice at radius r
        Point P(double r, double a) => new(CenterX + r * Math.Sin(centre + a), CenterY - r * Math.Cos(centre + a));
        var f0 = Phi(r0); var f1 = Phi(r1);
        var fig = new PathFigure { StartPoint = P(r0, -f0), IsClosed = true, IsFilled = true };
        fig.Segments.Add(new LineSegment(P(r1, -f1), true));
        fig.Segments.Add(new ArcSegment(P(r1, f1), new Size(r1, r1), 0, false, SweepDirection.Clockwise, true));
        fig.Segments.Add(new LineSegment(P(r0, f0), true));
        fig.Segments.Add(new ArcSegment(P(r0, -f0), new Size(r0, r0), 0, false, SweepDirection.Counterclockwise, true));
        var inset = new PathGeometry(new[] { fig });
        var widened = inset.GetWidenedPathGeometry(new Pen(Brushes.Black, 2 * Corner) { LineJoin = PenLineJoin.Round });
        var union = Geometry.Combine(inset, widened, GeometryCombineMode.Union, null);
        union.Freeze(); return union;
    }

}
