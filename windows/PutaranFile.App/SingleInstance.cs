using System.IO.Pipes;
using System.Text;

namespace PutaranFile.App;

/// <summary>One PutaranFile per user. A second launch (every file of an Explorer multi-selection starts one) hands its files to the running one through a named pipe and exits.
/// Nothing on the pipe is trusted: the receiver keeps existing regular files only, at most 200.</summary>
static class SingleInstance
{
    const string MutexName = @"Local\PutaranFile.SingleInstance.v1";
    static readonly string PipeName = "PutaranFile.Files." + Environment.UserName;
    public const string ShowToken = "--show", TestDonutToken = "--test-donut", QuitToken = "--quit";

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

    /// <summary><c>--quit</c> (the installer and the uninstaller use it): asks the running copy to close and waits until it is gone. A copy too old to know the request, or one that hangs, is ended;
    /// its jobs die with it (Job Object). True = no copy is running any more.</summary>
    public static bool QuitOther(int timeoutMs = 8000)
    {
        static bool Free() { using var m = TryOwn(); if (m is null) return false; m.ReleaseMutex(); return true; }
        bool Gone(int ms) { var until = Environment.TickCount64 + ms; while (!Free()) { if (Environment.TickCount64 > until) return false; Thread.Sleep(100); } return true; }
        if (Free()) return true;
        Forward(new[] { QuitToken }, 3000);
        if (Gone(timeoutMs)) return true;
        using var me = System.Diagnostics.Process.GetCurrentProcess();
        foreach (var p in System.Diagnostics.Process.GetProcessesByName("PutaranFile"))
            using (p) try { if (p.Id != me.Id && p.SessionId == me.SessionId) p.Kill(); } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        return Gone(3000);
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
