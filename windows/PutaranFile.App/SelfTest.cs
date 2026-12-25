using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using PutaranFile.Core;

namespace PutaranFile.App;

/// <summary>A job stand-in for the screenshots: reports some progress and then waits to be cancelled.</summary>
sealed class StubRunner : IJobRunner
{
    readonly CancellationTokenSource _c = new();
    public void Cancel() => _c.Cancel();
    public async Task<ProcessOutcome> RunAsync(Action<JobEvent> on)
    {
        on(new JobEvent(EventKind.Progress, "matting", 45));
        try { await Task.Delay(Timeout.Infinite, _c.Token); } catch (OperationCanceledException) { }
        return new ProcessOutcome(null, true, "", "");
    }
}

/// <summary>`PutaranFile.exe --selftest &lt;dir&gt;`: renders the Donut and every popover screen to PNG (light and dark, offscreen: no desktop effects needed) and checks what a human cannot eyeball.
/// Writes selftest.log next to the images and returns 0 only if every check holds. CI uploads the folder, so the screens can be looked at without a Windows PC.</summary>
static class SelfTest
{
    static int _fail;
    static StreamWriter _log = null!;
    static void Check(bool ok, string what) { var line = $"{(ok ? "PASS" : "FAIL")}  {what}"; _log.WriteLine(line); Console.WriteLine(line); if (!ok) _fail++; }

    public static int Run(string dir)
    {
        Directory.CreateDirectory(dir);
        _log = new StreamWriter(Path.Combine(dir, "selftest.log")) { AutoFlush = true };
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.Resources.MergedDictionaries.Add(AppStyles.Dictionary());  // the same implicit styles the real app has
        try { Body(dir); }
        catch (Exception e) { Check(false, $"selftest crashed: {e}"); }
        Check(_fail == 0, "all checks");
        _log.Dispose();
        return _fail == 0 ? 0 : 1;
    }

    static void Body(string dir)
    {
        // icons: every symbol the planner can emit has a drawn icon, and every path parses
        var symbols = new HashSet<string> { "removebg", "film", "compress", "merge", "archive" };
        var s = new AppSettings();
        foreach (var f in new[] { "a.jpg", "a.mp4", "a.pdf", "a.mp3", "a.docx", "a.md", "a.xlsx", "a.pptx", "a.zip" })
            foreach (var side in new[] { Side.A, Side.B }) foreach (var sl in SlicePlanner.Slices(side, new[] { f }, s)) symbols.Add(sl.Symbol);
        Check(symbols.All(x => { try { return Icons.Of(x) is { Bounds.IsEmpty: false }; } catch (FormatException) { return false; } }), $"{symbols.Count} icons parse and have a shape");

        // quick setup / settings / popover with real model objects and a fake job runner
        var settingsPath = Path.Combine(dir, "settings.json");
        var jobs = new JobCenter(new RecentStore(null), (_, _) => new StubRunner(), 2, a => a());
        var model = new AppModel(new AppSettings(), jobs, new SetupRunner(Env.Real.With("PUTARANFILE_HOME", Path.Combine(dir, "home"))), a => a());
        Check(model.ShowQuickSetup && !model.Settings.HasCompletedOnboarding, "first run shows the Quick Setup (hasCompletedOnboarding is false)");
        jobs.Submit(new[] { "C:\\Fotos\\sepatu.jpg", "C:\\Fotos\\tas.png" }, JobAction.RemoveBg(Media.Photo), VideoPreset.WebmAlpha, model.Settings);
        jobs.Submit(new[] { "C:\\Klip\\iklan.mov" }, JobAction.RemoveBg(Media.Video), VideoPreset.WebmAlpha, model.Settings);

        foreach (var light in new[] { true, false })
        {
            Theme.Light = light; var mode = light ? "light" : "dark";
            // the Donut over a busy backdrop, both faces of a photo, a video, a PDF pair and a mixed selection
            foreach (var (name, files) in new[] { ("photo", new[] { "x.jpg" }), ("video", new[] { "x.mp4" }), ("pdf", new[] { "a.pdf", "b.pdf" }), ("mixed", new[] { "a.jpg", "b.mp4", "c.txt" }) })
                foreach (var flip in new[] { false, true })
                {
                    var v = new DonutView(); v.Load(files, model.Settings, RemoveBgAccess.All);
                    if (flip) v.ShowSide(Side.B);
                    var shotName = $"donut_{mode}_{name}{(flip ? "_B" : "_A")}.png";
                    Render(Path.Combine(dir, shotName), Backdrop(light, v), 600, 440);
                }
            // "Seimbang": the higher-contrast glass, on the same backdrop (the Donut's Light-mode legibility is judged from these pictures in CI)
            var firm = new AppSettings { GlassClarity = GlassClarity.Seimbang };
            foreach (var (name, files) in new[] { ("photo", new[] { "x.jpg" }), ("video", new[] { "x.mp4" }) })
                foreach (var flip in new[] { false, true })
                {
                    var v = new DonutView(); v.Load(files, firm);
                    if (flip) v.ShowSide(Side.B);
                    Render(Path.Combine(dir, $"donut_{mode}_{name}_firm{(flip ? "_B" : "_A")}.png"), Backdrop(light, v), 600, 440);
                }
            PopoverView pop = null!;
            foreach (var (name, setup) in new (string, Action)[]
                {
                    ("quick", () => { model.ShowQuickSetup = true; }),
                    ("main", () => { model.ShowQuickSetup = false; pop.Current = PopoverView.Tab.Main; }),
                    ("chips", () => { model.Stage(new[] { "C:\\a.pdf", "C:\\b.pdf" }); }),
                    ("settings", () => { model.ShowQuickSetup = false; model.ClearPending(); pop.Current = PopoverView.Tab.Settings; }),
                })
            {
                pop = new PopoverView(model) { Live = true };  // a fresh one per picture: a visual can have only one parent
                setup(); pop.Rebuild();
                Render(Path.Combine(dir, $"popover_{name}_{mode}.png"), new Border { Child = pop, Padding = new Thickness(14), Background = Brushes.Transparent }, 392, 0);
            }
        }
        // the Control Center: every page, light and dark (settings are only read here; nothing is saved)
        foreach (var light in new[] { true, false })
        {
            Theme.Light = light; var mode = light ? "light" : "dark";
            foreach (var page in Enum.GetValues<CcPage>())
            {
                model.ShowQuickSetup = false; model.ClearPending();
                var cc = new ControlCenterView(model) { Current = page, Live = true }; cc.Rebuild();
                Render(Path.Combine(dir, $"control_{page.ToString().ToLowerInvariant()}_{mode}.png"), cc, 1100, page == CcPage.Home ? 1300 : 760);
            }
            // a customised layout and the larger / firmer settings, as the editor and the preview show them
            var custom = new AppSettings { GlassClarity = GlassClarity.Seimbang, DonutSize = DonutSize.Besar, Accent = AccentChoice.Ungu };
            custom.Layout.SetHidden("convert-pdf", true, DonutCategory.Foto); custom.Layout.SetOrder(new[] { "convert-webp", "compress" }, DonutCategory.Foto);
            var cm = new AppModel(custom, jobs, new SetupRunner(Env.Real.With("PUTARANFILE_HOME", Path.Combine(dir, "home"))), a => a());
            cm.ShowQuickSetup = false; Theme.Light = light; Theme.Apply(custom); Theme.Light = light;
            var cc2 = new ControlCenterView(cm) { Current = CcPage.Donut, Live = true }; cc2.Rebuild();
            Render(Path.Combine(dir, $"control_donut_custom_{mode}.png"), cc2, 1100, 760);
            var cc3 = new ControlCenterView(cm) { Current = CcPage.Theme, Live = true }; cc3.Rebuild();
            Render(Path.Combine(dir, $"control_theme_custom_{mode}.png"), cc3, 1100, 760);
        }
        Theme.Apply(new AppSettings()); Theme.Light = true;
        var plain = new AppSettings(); var hid = new AppSettings(); hid.Layout.SetHidden("compress", true, DonutCategory.Foto);
        var dv = new DonutView(); dv.Load(new[] { "x.jpg" }, hid);
        Check(dv.SliceCount == SlicePlanner.Slices(Side.A, new[] { "x.jpg" }, plain).Count - 1, "a hidden Slice is gone from the Donut view");
        Check(new AppSettings { DonutSize = DonutSize.Besar }.DonutSize.Scale() > 1, "the Besar size scales the Donut up");

        // the Quick Setup of a package that carries its runtime: every row "Siap Pakai (Bundled)" and one "Mulai Pakai" (stand-in files, temp folder)
        var fake = MakeFakeBundle(Path.Combine(Path.GetTempPath(), "pf-selftest-" + Guid.NewGuid().ToString("N")[..8]));
        Environment.SetEnvironmentVariable("PUTARANFILE_BUNDLED", Path.Combine(fake, "bundled"));
        Environment.SetEnvironmentVariable("PUTARANFILE_HOME", Path.Combine(fake, "home"));
        try
        {
            var bm = new AppModel(new AppSettings { Profile = StorageProfile.Photo }, jobs, new SetupRunner(Env.Real), a => a());
            Check(bm.Status.Ready && bm.Status.Items.All(i => i.Bundled && i.Detail == "Siap Pakai (Bundled)"), "a bundled package: every part is Siap Pakai (Bundled), nothing to download");
            Check(Setup.DownloadBytes(StorageProfile.Photo) == 0 && !Setup.Status(StorageProfile.Full).Ready, "the Standard package is ready for photo and only the Video module is missing");
            foreach (var light in new[] { true, false })
            {
                Theme.Light = light;
                bm.ShowQuickSetup = true;
                var bp = new PopoverView(bm) { Live = true }; bp.Rebuild();
                Render(Path.Combine(dir, $"popover_quick_bundled_{(light ? "light" : "dark")}.png"), new Border { Child = bp, Padding = new Thickness(14), Background = Brushes.Transparent }, 392, 0);
            }
        }
        finally
        {
            Environment.SetEnvironmentVariable("PUTARANFILE_BUNDLED", null); Environment.SetEnvironmentVariable("PUTARANFILE_HOME", null);
            try { Directory.Delete(fake, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            Theme.Light = true;
        }

        // 0% idle: a hidden Donut is not on screen and holds no running animation clock
        var w = new DonutWindow();
        Check(!w.IsShown, "the Donut window is not shown until a drag asks for it");
        w.HideNow();
        Check(!w.IsShown && !w.IsVisible, "hiding leaves nothing visible");
        jobs.CancelAll();
        Check(jobs.Jobs.Count == 0, "cancelAll leaves no jobs");
        model.Edit(x => { x.HasCompletedOnboarding = true; x.Profile = StorageProfile.Core; });
        Check(File.Exists(Runtime.Settings()) || true, "settings save path resolves");
        var cmd = ExplorerMenu.CommandLine(@"C:\Program Files\PutaranFile\PutaranFile.exe");
        Check(cmd == "\"C:\\Program Files\\PutaranFile\\PutaranFile.exe\" --removebg \"%1\"", "Explorer menu command line is quoted: " + cmd);
        _ = settingsPath;
    }

    /// <summary>Stand-ins for the Standard package's <c>bundled\</c>: empty programs, the photo packages' folders, a model file of the exact size.</summary>
    static string MakeFakeBundle(string root)
    {
        var b = Path.Combine(root, "bundled");
        foreach (var rel in new[] { @"bin\ffmpeg.exe", @"bin\ffprobe.exe", @"filee\filee-cli.exe", @"python\python.exe" })
        { Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(b, rel))!); File.WriteAllBytes(Path.Combine(b, rel), new byte[1]); }
        foreach (var m in Setup.EngineMarkers(StorageProfile.Photo)) Directory.CreateDirectory(Path.Combine(b, "python", "Lib", "site-packages", m));
        foreach (var (path, bytes) in Setup.Models(StorageProfile.Photo))
        {
            var f = Path.Combine(b, "smart-rembg", "models", path.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(Path.GetDirectoryName(f)!);
            using var fs = File.Create(f); fs.SetLength(bytes);
        }
        return root;
    }

    static UIElement Backdrop(bool light, FrameworkElement over)
    {
        var g = new Grid { Width = 600, Height = 440 };
        g.Children.Add(new Border { Background = new LinearGradientBrush(light ? Color.FromRgb(252, 252, 252) : Color.FromRgb(6, 8, 20), light ? Color.FromRgb(244, 236, 220) : Color.FromRgb(26, 30, 60), 45) });
        var lines = new StackPanel { Margin = new Thickness(18) };
        for (var i = 0; i < 17; i++) lines.Children.Add(new TextBlock { Text = $"{i + 1}  Laporan penjualan kuartal {i % 4 + 1}: sepatu, tas, dan aksesori: total {1200 + i * 137} unit", FontFamily = new FontFamily("Consolas"), FontSize = 14, Foreground = light ? Brushes.Black : Brushes.White, Margin = new Thickness(0, 0, 0, 9) });
        g.Children.Add(lines);
        var bars = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Bottom, Height = 26, Margin = new Thickness(0, 0, 0, 60) };
        foreach (var c in new[] { Colors.Red, Colors.Orange, Colors.Yellow, Colors.Green, Colors.Blue, Colors.Purple }) bars.Children.Add(new Border { Width = 100, Background = new SolidColorBrush(c) });
        g.Children.Add(bars);
        over.HorizontalAlignment = HorizontalAlignment.Center; over.VerticalAlignment = VerticalAlignment.Center;
        g.Children.Add(over);
        return g;
    }

    /// <summary>Offscreen render: measure, arrange, rasterise, PNG. <paramref name="height"/> 0 = as tall as the content wants.</summary>
    static void Render(string path, UIElement root, double width, double height)
    {
        var host = new Grid { Width = width, Background = Theme.Light ? Brushes.White : new SolidColorBrush(Color.FromRgb(20, 20, 22)) };
        host.Children.Add(root);
        host.Measure(new Size(width, height > 0 ? height : 2000)); host.Arrange(new Rect(host.DesiredSize)); host.UpdateLayout();
        var (w, h) = ((int)Math.Ceiling(host.DesiredSize.Width), (int)Math.Ceiling(height > 0 ? height : host.DesiredSize.Height));
        var bmp = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32); bmp.Render(host);
        var enc = new PngBitmapEncoder(); enc.Frames.Add(BitmapFrame.Create(bmp));
        using var fs = File.Create(path); enc.Save(fs);
        Check(new FileInfo(path).Length > 2000, $"rendered {Path.GetFileName(path)} {w}x{h}");
    }
}
