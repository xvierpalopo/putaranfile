using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;


namespace PutaranFile.App;

/// <summary>Colours that follow Windows' light/dark app setting, and the small UI builders every screen shares (the UI is built in code: no XAML to compile).</summary>
static class Theme
{
    public static bool Light = DetectLight();

    static bool DetectLight()
    {
        try { return Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is not 0; }
        catch (Exception e) when (e is System.Security.SecurityException or IOException) { return true; }
    }

    static SolidColorBrush B(string hex) { var b = (SolidColorBrush)new BrushConverter().ConvertFromString(hex)!; b.Freeze(); return b; }

    public static Brush Panel => B(Light ? "#F6F6F8" : "#262628");
    public static Brush Card => B(Light ? "#0D000000" : "#14FFFFFF");
    public static Brush Text => B(Light ? "#1B1B1D" : "#F2F2F4");
    public static Brush Dim => B(Light ? "#6B6B70" : "#A0A0A8");
    public static Brush Faint => B(Light ? "#9A9AA0" : "#6E6E76");
    public static Brush Accent => B("#0A84FF");
    public static Brush Ok => B("#30B04F");
    public static Brush Warn => B("#E8890C");
    public static Brush Bad => B("#E5484D");
    public static Brush Line => B(Light ? "#22000000" : "#33FFFFFF");
}

static class Icons
{
    // 24x24 line icons, drawn with a round 1.6 stroke: no font to depend on
    static readonly Dictionary<string, string> Data = new()
    {
        ["photo"] = "M4,5 H20 V19 H4 Z M4,16 L9,11 L13,15 L16,12 L20,16 M14,8.5 a1.5,1.5 0 1,0 3,0 a1.5,1.5 0 1,0 -3,0",
        ["removebg"] = "M9,10 a3,3 0 1,0 6,0 a3,3 0 1,0 -6,0 M5.5,20 C5.5,16 8.5,14 12,14 C15.5,14 18.5,16 18.5,20 M3,8 V4 H7 M17,4 H21 V8 M21,16 V20 H17 M7,20 H3 V16",
        ["film"] = "M4,5 H20 V19 H4 Z M8,5 V19 M16,5 V19 M4,9 H8 M4,15 H8 M16,9 H20 M16,15 H20",
        ["audio"] = "M5,10 V14 M9,6 V18 M13,3 V21 M17,8 V16 M21,11 V13",
        ["pdf"] = "M6,3 H14 L19,8 V21 H6 Z M14,3 V8 H19 M9,13 H16 M9,17 H16",
        ["doc"] = "M6,3 H14 L19,8 V21 H6 Z M14,3 V8 H19 M9,13 H16 M9,17 H16",
        ["folder"] = "M3,6 H10 L12,8 H21 V19 H3 Z",
        ["archive"] = "M4,4 H20 V9 H4 Z M5,9 V20 H19 V9 M10,13 H14",
        ["table"] = "M3,5 H21 V19 H3 Z M3,10 H21 M3,15 H21 M9,5 V19 M15,5 V19",
        ["compress"] = "M4,4 L10,10 M10,5 V10 H5 M20,20 L14,14 M14,19 V14 H19",
        ["merge"] = "M5,4 H12 V10 H5 Z M12,14 H19 V20 H12 Z M12,7 H19 V14 M12,17 H8",
        ["convert"] = "M4,9 H17 M13,5 L17,9 L13,13 M20,15 H7 M11,11 L7,15 L11,19",
        ["cpu"] = "M7,7 H17 V17 H7 Z M10,10 H14 V14 H10 Z M9,3 V7 M15,3 V7 M9,17 V21 M15,17 V21 M3,9 H7 M3,15 H7 M17,9 H21 M17,15 H21",
        ["check"] = "M5,12.5 L10,17.5 L19,7.5",
        ["warn"] = "M12,4 L21,19 H3 Z M12,10 V14 M12,16.5 V17",
        ["close"] = "M6,6 L18,18 M18,6 L6,18",
        ["search"] = "M5,11 a6,6 0 1,0 12,0 a6,6 0 1,0 -12,0 M16,16 L21,21",
        ["drop"] = "M12,4 V15 M7,10 L12,15 L17,10 M5,19 H19",
    };
    static readonly Dictionary<string, Geometry> Cache = new();

    public static Geometry Of(string name)
    {
        if (!Cache.TryGetValue(name, out var g)) { g = Geometry.Parse(Data.GetValueOrDefault(name) ?? Data["doc"]); g.Freeze(); Cache[name] = g; }
        return g;
    }

    /// <summary>A line icon of <paramref name="size"/> device-independent pixels.</summary>
    public static FrameworkElement Make(string name, double size, Brush stroke, double thickness = 1.6) => new Viewbox
    {
        Width = size, Height = size, IsHitTestVisible = false,
        Child = new System.Windows.Shapes.Path { Data = Of(name), Stroke = stroke, StrokeThickness = thickness, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round, Width = 24, Height = 24 },
    };
}

static class Ui
{
    public static TextBlock Text(string s, double size = 13, Brush? fg = null, FontWeight? weight = null, bool wrap = false) => new()
    {
        Text = s, FontSize = size, Foreground = fg ?? Theme.Text, FontWeight = weight ?? FontWeights.Normal, FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI"),
        TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap, TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
    };

    public static Button Button(string label, Action click, bool primary = false, bool enabled = true, double minWidth = 0)
    {
        var b = new Button
        {
            Content = Text(label, 12.5, primary ? Brushes.White : Theme.Text, primary ? FontWeights.SemiBold : null), Padding = new Thickness(12, 6, 12, 6), MinWidth = minWidth,
            Background = primary ? Theme.Accent : Theme.Card, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand, IsEnabled = enabled, Margin = new Thickness(0, 0, 6, 0),
            Template = RoundedButton(),
        };
        b.Click += (_, _) => click();
        return b;
    }

    static ControlTemplate RoundedButton()
    {
        var t = new ControlTemplate(typeof(Button));
        var border = new FrameworkElementFactory(typeof(Border));
        border.SetBinding(Border.BackgroundProperty, new System.Windows.Data.Binding("Background") { RelativeSource = System.Windows.Data.RelativeSource.TemplatedParent });
        border.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
        border.SetBinding(Border.PaddingProperty, new System.Windows.Data.Binding("Padding") { RelativeSource = System.Windows.Data.RelativeSource.TemplatedParent });
        var cp = new FrameworkElementFactory(typeof(ContentPresenter));
        cp.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        cp.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        border.AppendChild(cp);
        t.VisualTree = border;
        var dim = new Trigger { Property = UIElement.IsEnabledProperty, Value = false }; dim.Setters.Add(new Setter(UIElement.OpacityProperty, 0.4));
        var hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true }; hover.Setters.Add(new Setter(UIElement.OpacityProperty, 0.85));
        t.Triggers.Add(dim); t.Triggers.Add(hover);
        return t;
    }

    public static Border Card(UIElement content, Thickness? pad = null) => new() { Child = content, Background = Theme.Card, CornerRadius = new CornerRadius(12), Padding = pad ?? new Thickness(10), Margin = new Thickness(0, 0, 0, 10) };

    public static StackPanel Stack(params UIElement[] children)
    {
        var s = new StackPanel();
        foreach (var c in children) s.Children.Add(c);
        return s;
    }

    public static UIElement Section(string title, params UIElement[] children)
    {
        var s = Stack(Text(title, 11.5, Theme.Dim, FontWeights.SemiBold));
        ((TextBlock)s.Children[0]).Margin = new Thickness(0, 0, 0, 6);
        foreach (var c in children) s.Children.Add(c);
        s.Margin = new Thickness(0, 0, 0, 14);
        return s;
    }

    /// <summary>A row of mutually exclusive choices (the segmented control of the macOS version).</summary>
    public static FrameworkElement Segments<T>(IEnumerable<(string Label, T Value)> options, T current, Action<T> pick) where T : notnull
    {
        var grid = new UniformGrid { Rows = 1 };
        foreach (var (label, value) in options)
        {
            var on = EqualityComparer<T>.Default.Equals(value, current);
            var b = new Button { Content = Text(label, 12, on ? Brushes.White : Theme.Text, on ? FontWeights.SemiBold : null), Background = on ? Theme.Accent : Theme.Card, Padding = new Thickness(6, 5, 6, 5), Margin = new Thickness(0, 0, 3, 0),
                BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand, Template = RoundedButton() };
            var v = value; b.Click += (_, _) => pick(v);
            grid.Children.Add(b);
        }
        return grid;
    }

    public static ProgressBar Bar(double value) => new() { Minimum = 0, Maximum = 1, Value = value, Height = 6, Foreground = Theme.Accent, Background = Theme.Card, BorderThickness = new Thickness(0) };

    public sealed class UniformGrid : System.Windows.Controls.Primitives.UniformGrid { }
}
