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
        if (args.Length >= 2 && args[0] == "--selftest") return SelfTest.Run(args[1]);

        var files = ExplorerMenu.FilesFromArgs(args);
        var mutex = SingleInstance.TryOwn();
        if (mutex is null)  // already running: hand the files over (or just ask it to show itself) and leave
            return SingleInstance.Forward(files.Count > 0 ? files : new List<string> { SingleInstance.ShowToken }) ? 0 : 1;
        new PutaranApp(files, mutex).Run();
        return 0;
    }
}
