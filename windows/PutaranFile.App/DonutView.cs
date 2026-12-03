using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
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
    string _caption = "";
    int? _hover;
    Point _cursor = new(CenterX, CenterY);
    readonly TextBlock _captionText;
    readonly Border _captionPill;
    readonly ScaleTransform _flip = new(1, 1);
    readonly List<Shapes.Path> _bodies = new(), _rims = new();

    public DonutView()
    {
        Width = Height = Size; Background = Brushes.Transparent; AllowDrop = true;
        RenderTransform = _flip; RenderTransformOrigin = new Point(0.5, 0.5);
        _captionText = Ui.Text("", 12.5, Brushes.White, FontWeights.SemiBold);
        _captionText.TextAlignment = TextAlignment.Center;
        _captionPill = new Border { Child = _captionText, CornerRadius = new CornerRadius(12), Padding = new Thickness(11, 4, 11, 4), BorderThickness = new Thickness(1), IsHitTestVisible = false };
        StyleCaption();
        DragOver += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); };
        MouseMove += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); };
    }

    // Light mode: dark ink with a white halo and a dark hairline on every slice (white-on-light vanished in v0.2.0); dark mode keeps white ink with a black halo.
    // The bodies stay near-clear in both: the glass is never made opaque to get contrast.
    static Color Ink => Theme.Light ? Color.FromRgb(16, 18, 26) : Colors.White;
    static Color Halo => Theme.Light ? Colors.White : Colors.Black;
    static Brush BodyFill(bool hover) => new SolidColorBrush(Theme.Light ? (hover ? Color.FromArgb(70, 10, 132, 255) : Color.FromArgb(30, 16, 18, 26)) : Color.FromArgb(hover ? (byte)70 : (byte)15, 255, 255, 255));
    static DropShadowEffect HaloEffect() => new() { Color = Halo, BlurRadius = Theme.Light ? 6 : 4, ShadowDepth = 0, Opacity = Theme.Light ? 1.0 : 0.65 };

    void StyleCaption()
    {
        _captionText.Foreground = new SolidColorBrush(Ink);
        _captionText.Effect = HaloEffect();
        _captionPill.Background = new SolidColorBrush(Theme.Light ? Color.FromArgb(60, 255, 255, 255) : Color.FromArgb(18, 255, 255, 255));
        _captionPill.BorderBrush = new SolidColorBrush(Theme.Light ? Color.FromArgb(120, 16, 18, 26) : Color.FromArgb(70, 255, 255, 255));
    }

    public Side CurrentSide => _side;
    public int SliceCount => (_side == Side.A ? _a : _b).Count;
    public bool HasSlices => _a.Count + _b.Count > 0;

    /// <summary>Plan both faces for <paramref name="files"/>; false = nothing this app can do with them, so no Donut.</summary>
    public bool Load(IReadOnlyList<string> files, AppSettings s)
    {
        _a = SlicePlanner.Slices(Side.A, files, s); _b = SlicePlanner.Slices(Side.B, files, s);
        var cls = SlicePlanner.PrimaryClass(files);
        _caption = files.Count == 1 ? Path.GetFileName(files[0].TrimEnd('\\', '/')) : $"{files.Count} {(cls?.Noun() ?? "file")}";
        _side = Side.A; _hover = null; _flip.ScaleX = 1;
        StyleCaption();
        Rebuild();
        return HasSlices;
    }

    void Rebuild()
    {
        Children.Clear(); _bodies.Clear(); _rims.Clear();
        var slices = _side == Side.A ? _a : _b;
        var n = slices.Count;
        if (n == 0) { Children.Add(_captionPill); PlaceCaption(); return; }
        var (rin, rout) = DonutGeometry.Radii(n);
        for (var i = 0; i < n; i++)
        {
            var s = slices[i]; var idx = i;
            var geo = SectorGeometry(i, n, rin, rout);
            var body = new Shapes.Path { Data = geo, Fill = BodyFill(false), Tag = s };  // ~0.06-0.12: crystal clear
            if (Theme.Light) { body.Stroke = new SolidColorBrush(Color.FromArgb(150, 16, 18, 26)); body.StrokeThickness = 1; }  // the separator that white rims cannot give on a light desktop
            var rim = new Shapes.Path { Data = geo, Stroke = RimBrush(), StrokeThickness = Theme.Light ? 1.6 : 1.1, IsHitTestVisible = false };
            body.MouseEnter += (_, _) => SetHover(idx); body.MouseLeave += (_, _) => SetHover(null);
            body.DragEnter += (_, e) => { SetHover(idx); e.Effects = DragDropEffects.Copy; e.Handled = true; };
            body.DragOver += (_, e) => { _cursor = e.GetPosition(this); UpdateRim(); e.Effects = DragDropEffects.Copy; e.Handled = true; };
            body.DragLeave += (_, _) => SetHover(null);
            body.Drop += (_, e) => { e.Handled = true; Chosen?.Invoke(s, e.Data.GetData(DataFormats.FileDrop) as string[]); };
            body.MouseLeftButtonUp += (_, _) => Chosen?.Invoke(s, null);
            _bodies.Add(body); _rims.Add(rim);
            Children.Add(body); Children.Add(rim);

            var mid = (rin + rout) / 2; var ang = n == 1 ? 0 : 2 * Math.PI * i / n;
            var label = new StackPanel { Width = 72, IsHitTestVisible = false, Effect = HaloEffect() };
            var icon = Icons.Make(s.Symbol, 22, new SolidColorBrush(Ink), Theme.Light ? 2.0 : 1.7); icon.HorizontalAlignment = HorizontalAlignment.Center;
            label.Children.Add(icon);
            var t = Ui.Text(s.Title, 10.5, new SolidColorBrush(Ink), Theme.Light ? FontWeights.Bold : FontWeights.SemiBold); t.TextAlignment = TextAlignment.Center; t.HorizontalAlignment = HorizontalAlignment.Center; t.Margin = new Thickness(0, 2, 0, 0);
            label.Children.Add(t);
            SetLeft(label, CenterX + mid * Math.Sin(ang) - 36); SetTop(label, CenterY - mid * Math.Cos(ang) - 17);
            Children.Add(label);
        }
        _captionText.Text = _caption;
        Children.Add(_captionPill); PlaceCaption();
        UpdateRim();
    }

    void PlaceCaption()
    {
        _captionPill.Measure(new Size(Size, 40));
        SetLeft(_captionPill, CenterX - _captionPill.DesiredSize.Width / 2);
        SetTop(_captionPill, Math.Min(Size - _captionPill.DesiredSize.Height - 2, CenterY + DonutGeometry.Radii(Math.Max(SliceCount, 1)).Outer + 12));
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
        var sc = new ScaleTransform(0.86, 0.86, CenterX, CenterY);
        var group = new TransformGroup(); group.Children.Add(_flip); group.Children.Add(sc);
        RenderTransform = group;
        var anim = new DoubleAnimation(0.86, 1, TimeSpan.FromMilliseconds(260)) { EasingFunction = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.4 } };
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

    /// <summary>The whole ring as pixels-per-DIP-scaled outlines, for the window region (blur is only wanted where there is glass).</summary>
    public (double Inner, double Outer, double CaptionX, double CaptionY, double CaptionW, double CaptionH) RegionInfo()
    {
        var (rin, rout) = DonutGeometry.Radii(Math.Max(SliceCount, 1));
        return (rin, rout, GetLeft(_captionPill), GetTop(_captionPill), _captionPill.DesiredSize.Width, _captionPill.DesiredSize.Height);
    }
}
