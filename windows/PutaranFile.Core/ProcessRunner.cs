using System.Diagnostics;
using System.Text;

namespace PutaranFile.Core;

/// <param name="ExitCode">null when it never exited normally (killed).</param>
public sealed record ProcessOutcome(int? ExitCode, bool Cancelled, string Stdout, string StderrTail);

/// <summary>Something that runs a Job and can be cancelled: a child process, or the in-process zip.</summary>
public interface IJobRunner
{
    Task<ProcessOutcome> RunAsync(Action<JobEvent> onEvent);
    void Cancel();
}

/// <summary>The only place that starts external programs. One child process per Job, inside its own Win32 Job Object: Cancel (or the app exiting, or crashing)
/// kills the whole tree: python.exe, ffmpeg.exe, filee-cli.exe and whatever they started. Elsewhere (tests on macOS/Linux) it kills the process tree instead.</summary>
public sealed class ProcessRunner : IJobRunner
{
    static readonly List<ProcessRunner> Active = new();
    static IDisposable? _appJob;

    readonly ProcessStartInfo _psi;
    readonly bool _captureStdout;
    readonly Func<string, JobEvent?>? _stderrEvents;
    readonly Action<string>? _stdoutLines;
    readonly object _lock = new();
    Process? _proc;
    bool _cancelled;
    IDisposable? _job;
    Action? _terminateJob;

    public ProcessRunner(string executable, IEnumerable<string> arguments, IReadOnlyDictionary<string, string>? environment = null, bool captureStdout = false,
                         string? workingDirectory = null, Func<string, JobEvent?>? stderrEvents = null, Action<string>? stdoutLines = null)
    {
        _psi = new ProcessStartInfo(executable)
        {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true,
            StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in arguments) _psi.ArgumentList.Add(a);  // no shell, no quoting to get wrong: names with spaces, &, %, ^ are one argument each
        if (workingDirectory is not null) _psi.WorkingDirectory = workingDirectory;
        if (environment is not null) foreach (var (k, v) in environment) _psi.Environment[k] = v;
        _captureStdout = captureStdout; _stderrEvents = stderrEvents; _stdoutLines = stdoutLines;
    }

    public int? Pid { get { lock (_lock) return _proc?.Id; } }

    /// <summary>Call once at startup: the app joins a kill-on-close job, so even a crash cannot leave a child behind.</summary>
    public static void ProtectApp()
    {
        if (OperatingSystem.IsWindows() && _appJob is null) _appJob = JobObject.ProtectCurrentProcess();
    }

    /// <summary>The app is exiting: nothing may outlive it.</summary>
    public static void TerminateAll()
    {
        List<ProcessRunner> all; lock (Active) all = Active.ToList();
        foreach (var r in all) r.Cancel();
    }

    public async Task<ProcessOutcome> RunAsync(Action<JobEvent> onEvent)
    {
        var p = new Process { StartInfo = _psi };
        lock (_lock)
        {
            if (_cancelled) return new ProcessOutcome(null, true, "", "");
            p.Start();  // Win32Exception when the program is missing: the caller reports it
            _proc = p;
            if (OperatingSystem.IsWindows())
            {
                var j = JobObject.TryCreate();
                if (j is not null && j.Assign(p)) { _job = j; _terminateJob = j.Terminate; } else j?.Dispose();
            }
        }
        lock (Active) Active.Add(this);
        try { p.StandardInput.Close(); } catch (IOException) { }

        var stdout = new StringBuilder();
        var tail = new Queue<string>();
        var outTask = Task.Run(() =>
        {
            string? line;
            while ((line = p.StandardOutput.ReadLine()) is not null)
            {
                _stdoutLines?.Invoke(line);
                if (_captureStdout) { lock (stdout) stdout.AppendLine(line); }
                else if (JobEvent.Decode(line.Trim()) is { } e) onEvent(e);
            }
        });
        var errTask = Task.Run(() =>
        {
            string? line;
            while ((line = p.StandardError.ReadLine()) is not null)
            {
                if (_stderrEvents?.Invoke(line.Trim()) is { } e) onEvent(e);
                lock (tail) { tail.Enqueue(line); while (tail.Count > 40) tail.Dequeue(); }
            }
        });
        try
        {
            await p.WaitForExitAsync();
            // a straggler that inherited our pipes must not hold us here: give the readers a moment, then close the job (kills it)
            if (!Task.WaitAll(new Task[] { outTask, errTask }, 3000)) { Kill(); Task.WaitAll(new Task[] { outTask, errTask }, 3000); }
        }
        finally
        {
            lock (Active) Active.Remove(this);
            bool cancelled; int? code = null;
            lock (_lock) { cancelled = _cancelled; try { if (p.HasExited) code = p.ExitCode; } catch (InvalidOperationException) { } }
            _job?.Dispose();  // KILL_ON_JOB_CLOSE: nothing in it survives the end of the Job
            _job = null;
            p.Dispose();
            _result = new ProcessOutcome(cancelled ? null : code, cancelled, stdout.ToString(), string.Join("\n", tail));
        }
        return _result;
    }

    ProcessOutcome _result = new(null, false, "", "");

    /// <summary>Kills the whole process tree now (no graceful step on Windows: Python cannot be signalled from a GUI app, and its leftovers are swept by the caller).</summary>
    public void Cancel()
    {
        lock (_lock) { _cancelled = true; }
        Kill();
    }

    void Kill()
    {
        Process? p; Action? term;
        lock (_lock) { p = _proc; term = _terminateJob; }
        if (p is null) return;
        try
        {
            if (term is not null) term();
            else if (!p.HasExited) p.Kill(entireProcessTree: true);
        }
        catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }  // already gone
    }
}
