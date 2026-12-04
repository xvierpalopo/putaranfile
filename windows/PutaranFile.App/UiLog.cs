using System.Text;

namespace PutaranFile.App;

/// <summary>Short diagnostics for the Donut and Explorer detection: %LOCALAPPDATA%\PutaranFile\logs\ui-debug.log (trimmed at 256 KB). Never throws.</summary>
static class UiLog
{
    static readonly object Gate = new();
    public static string PathOf => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PutaranFile", "logs", "ui-debug.log");

    public static void Write(string line)
    {
        try
        {
            lock (Gate)
            {
                var p = PathOf; Directory.CreateDirectory(Path.GetDirectoryName(p)!);
                if (File.Exists(p) && new FileInfo(p).Length > 256 * 1024) File.WriteAllText(p, "");
                File.AppendAllText(p, $"{DateTime.Now:HH:mm:ss.fff} {line}{Environment.NewLine}", Encoding.UTF8);
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
