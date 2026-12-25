using System.Text;

namespace PutaranFile.App;

/// <summary>Short diagnostics for the Donut and Explorer detection: %LOCALAPPDATA%\PutaranFile\logs\ui-debug.log (trimmed at 256 KB). Never throws.</summary>
static class UiLog
{
    static readonly object Gate = new();
    public static string PathOf => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PutaranFile", "logs", "ui-debug.log");

    public static string ErrorPath => Path.Combine(Path.GetDirectoryName(PathOf)!, "error.log");

    /// <summary>An error nobody caught, with its stack: what to attach to an issue.</summary>
    public static void Error(Exception? e) => Append(ErrorPath, $"{DateTime.Now:yyyy-MM-dd} {typeof(UiLog).Assembly.GetName().Version} {e}");

    public static void Write(string line) => Append(PathOf, line);

    static void Append(string p, string line)
    {
        try
        {
            lock (Gate)
            {
                Directory.CreateDirectory(Path.GetDirectoryName(p)!);
                if (File.Exists(p) && new FileInfo(p).Length > 256 * 1024) File.WriteAllText(p, "");
                File.AppendAllText(p, $"{DateTime.Now:HH:mm:ss.fff} {line}{Environment.NewLine}", Encoding.UTF8);
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
