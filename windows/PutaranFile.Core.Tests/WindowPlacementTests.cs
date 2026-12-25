using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

public class WindowPlacementTests
{
    [Theory]
    [InlineData(1920, 1040)]  // Full HD, 100%
    [InlineData(1280, 680)]   // Full HD laptop, 150%
    [InlineData(1097, 577)]   // Full HD laptop, 175%
    [InlineData(1093, 574)]   // 1366x768, 125%
    [InlineData(1024, 720)]
    public void TheWindowAlwaysFitsTheWorkArea(double w, double h)
    {
        var area = new Box(0, 40, w, h);  // a taskbar at the top
        var b = WindowPlacement.Centered(1100, 740, area);
        Assert.True(b.X >= area.X && b.Y >= area.Y && b.Right <= area.Right && b.Bottom <= area.Bottom, $"{b} in {area}");
        Assert.Equal(Math.Min(1100, w), b.Width); Assert.Equal(Math.Min(740, h), b.Height);
        Assert.True(WindowPlacement.Reachable(b, area));
    }

    [Fact]
    public void AWindowWhoseMonitorIsGoneIsNotReachable()
    {
        var screens = new Box(0, 0, 1920, 1080);
        Assert.False(WindowPlacement.Reachable(new(2500, 100, 1100, 740), screens));
        Assert.False(WindowPlacement.Reachable(new(300, -40, 1100, 740), screens));   // the title bar is above the edge
        Assert.True(WindowPlacement.Reachable(new(-900, 200, 1100, 740), screens));   // pushed to the side on purpose, still 200 units to grab
    }
}
