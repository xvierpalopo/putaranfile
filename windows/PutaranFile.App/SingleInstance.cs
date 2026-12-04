using System.IO.Pipes;
using System.Text;

namespace PutaranFile.App;

/// <summary>One PutaranFile per user. A second launch (every file of an Explorer multi-selection starts one) hands its files to the running one through a named pipe and exits.
/// Nothing on the pipe is trusted: the receiver keeps existing regular files only, at most 200.</summary>
static class SingleInstance
{
    const string MutexName = @"Local\PutaranFile.SingleInstance.v1";
    static readonly string PipeName = "PutaranFile.Files." + Environment.UserName;
    public const string ShowToken = "--show", TestDonutToken = "--test-donut";

    public static Mutex? TryOwn()
    {
        var m = new Mutex(true, MutexName, out var created);
        if (created) return m;
        m.Dispose();
        return null;
    }

    /// <summary>Sends one path per line. Retries for a few seconds: the first instance may still be starting its pipe.</summary>
    public static bool Forward(IEnumerable<string> lines, int timeoutMs = 6000)
    {
        try
        {
            using var c = new NamedPipeClientStream(".", PipeName, PipeDirection.Out);
            c.Connect(timeoutMs);
            using var w = new StreamWriter(c, new UTF8Encoding(false));
            foreach (var l in lines) w.WriteLine(l);
            return true;
        }
        catch (Exception e) when (e is TimeoutException or IOException or UnauthorizedAccessException) { return false; }
    }

    /// <summary>Accepts connections on a background thread until the process ends. <paramref name="onLines"/> runs on that thread.</summary>
    public static void Listen(Action<List<string>> onLines)
    {
        var t = new Thread(() =>
        {
            while (true)
            {
                try
                {
                    using var s = new NamedPipeServerStream(PipeName, PipeDirection.In, 4, PipeTransmissionMode.Byte, PipeOptions.None);
                    s.WaitForConnection();
                    using var r = new StreamReader(s, Encoding.UTF8);
                    var lines = new List<string>();
                    string? line;
                    while ((line = r.ReadLine()) is not null && lines.Count < 400) lines.Add(line);
                    onLines(lines);
                }
                catch (IOException) { Thread.Sleep(200); }
            }
        }) { IsBackground = true, Name = "PutaranFile.pipe" };
        t.Start();
    }
}
