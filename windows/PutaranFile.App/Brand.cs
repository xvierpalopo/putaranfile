using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;

namespace PutaranFile.App;

/// <summary>The logo: the squircle PNG embedded from Assets\logo.png (made by assets\make-icons.py). When the file is absent the app falls back to a drawn donut in the accent colour, so a missing asset never breaks a screen.</summary>
static class Brand
{
    static BitmapSource? _logo; static bool _tried;

    public static BitmapSource? LogoBitmap()
    {
        if (_tried) return _logo; _tried = true;
        try
        {
            using var s = typeof(Brand).Assembly.GetManifestResourceStream("logo.png");
            if (s is null) return null;
            var d = BitmapDecoder.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            _logo = d.Frames[0]; _logo.Freeze();
        }
        catch (Exception e) when (e is IOException or NotSupportedException or InvalidOperationException) { }
        return _logo;
    }

    /// <summary>The logo at <paramref name="size"/> DIP with a subtle shadow (the squircle shape is already in the picture).</summary>
    public static FrameworkElement Logo(double size, bool shadow = true)
    {
        FrameworkElement el;
        if (LogoBitmap() is { } b)
        {
            var img = new Image { Source = b, Width = size, Height = size, Stretch = Stretch.Uniform };
            RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
            el = img;
        }
        else
        {
            el = new Border { Width = size, Height = size, CornerRadius = new CornerRadius(size * 0.26), Background = Theme.Accent, Child = Icons.Make("donut", size * 0.6, Theme.OnAccent, 1.8) };
        }
        if (shadow) el.Effect = new DropShadowEffect { BlurRadius = size * 0.35, ShadowDepth = size * 0.07, Opacity = 0.32, Color = Colors.Black, Direction = 270 };
        return el;
    }
}
