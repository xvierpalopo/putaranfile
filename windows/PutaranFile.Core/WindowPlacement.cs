namespace PutaranFile.Core;

/// <summary>A rectangle in WPF units (pixels divided by the display scale).</summary>
public readonly record struct Box(double X, double Y, double Width, double Height)
{
    public double Right => X + Width;
    public double Bottom => Y + Height;
}

/// <summary>Keeps the Control Center on the screen. A 1920x1080 laptop at 150% has 1280x720 units, less the taskbar: a window taller than that put its title bar above the edge, where it cannot be grabbed.</summary>
public static class WindowPlacement
{
    /// <summary>The wanted size, no larger than the work area, in its middle.</summary>
    public static Box Centered(double width, double height, Box area)
    {
        var (w, h) = (Math.Min(width, area.Width), Math.Min(height, area.Height));
        return new(area.X + (area.Width - w) / 2, area.Y + (area.Height - h) / 2, w, h);
    }

    /// <summary>Can the window still be grabbed: a good piece of its title bar inside <paramref name="screens"/> (all monitors together)? False after the monitor it was on is gone.</summary>
    public static bool Reachable(Box window, Box screens) =>
        Math.Min(window.Right, screens.Right) - Math.Max(window.X, screens.X) >= 120 && window.Y >= screens.Y && window.Y + 30 <= screens.Bottom;
}
