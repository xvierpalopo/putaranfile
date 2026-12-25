using System.Windows;
using PutaranFile.Core;

namespace PutaranFile.App;

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        // headless: the two switches the Explorer-menu scripts and Settings share
        if (args.Contains("--install-menu") || args.Contains("--uninstall-menu"))
        {
            var reg = new HkcuRegistry();
            if (args.Contains("--install-menu")) ExplorerMenu.Install(reg, Environment.ProcessPath!); else ExplorerMenu.Uninstall(reg);
            return 0;
        }
        if (args.Contains("--quit")) return SingleInstance.QuitOther() ? 0 : 1;
        if (args.Length >= 2 && args[0] == "--doctor") return Doctor(args[1], args.Contains("--full") ? StorageProfile.Full : StorageProfile.Photo);
        if (args.Length >= 2 && args[0] == "--selftest") return SelfTest.Run(args[1]);

        var files = ExplorerMenu.FilesFromArgs(args);
        var testDonut = args.Contains("--test-donut");
        var background = LaunchMode.IsBackground(args);  // what Launch at Login passes: the tray icon and nothing else
        var mutex = SingleInstance.TryOwn();
        if (mutex is null)  // already running: hand the files over (or just ask it to show itself) and leave
        {
            if (testDonut) return SingleInstance.Forward(new List<string> { SingleInstance.TestDonutToken }) ? 0 : 1;
            if (background && files.Count == 0) return 0;  // a login-time start of a copy that is already up has nothing to say
            return SingleInstance.Forward(files.Count > 0 ? files : new List<string> { SingleInstance.ShowToken }) ? 0 : 1;
        }
        AppDomain.CurrentDomain.UnhandledException += (_, e) => UiLog.Error(e.ExceptionObject as Exception);
        new PutaranApp(files, mutex, background) { TestDonutAtStart = testDonut }.Run();
        return 0;
    }

    /// <summary><c>--doctor &lt;file&gt; [--full]</c>: what this copy of the app finds on this PC, as text (a windowed exe has no console). 0 = everything the pack needs is there.</summary>
    static int Doctor(string report, StorageProfile profile)
    {
        var st = Setup.Status(profile); var on = Setup.InstalledEngines();
        File.WriteAllLines(report, st.Items.Select(i => $"{(i.Ok ? "ok     " : "MISSING")} {i.Title}: {i.Detail}")
            .Append($"bundled: {Runtime.Bundled() ?? "-"}").Append($"data: {Runtime.Home()}").Append($"remove bg: foto={on.Photo} video={on.Video}").Append($"gpu: {Hardware.Detect().Name}"));
        return st.Ready ? 0 : 1;
    }
}
