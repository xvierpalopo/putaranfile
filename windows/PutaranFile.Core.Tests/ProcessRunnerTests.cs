using System.Diagnostics;
using System.Text;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

/// <summary>The same behaviour on both families: a script that is /bin/sh on macOS/Linux and PowerShell on Windows.</summary>
static class Sh
{
    public static (string Exe, string[] Args) Of(string unix, string windows) => OperatingSystem.IsWindows()
        ? ("powershell.exe", new[] { "-NoProfile", "-NonInteractive", "-EncodedCommand", Convert.ToBase64String(Encoding.Unicode.GetBytes(windows)) })
        : ("/bin/sh", new[] { "-c", unix });

    /// <summary>How many processes of the marker program are alive (sleep 61.37 / ping -n 61).</summary>
    public static int Alive() => OperatingSystem.IsWindows()
        ? Process.GetProcessesByName("ping").Length
        : Run("/usr/bin/pgrep", "-f", "sleep 61.37").Split('\n', StringSplitOptions.RemoveEmptyEntries).Length;

    static string Run(string exe, params string[] args)
    {
        var psi = new ProcessStartInfo(exe) { RedirectStandardOutput = true, UseShellExecute = false };
        foreach (var a in args) psi.ArgumentList.Add(a);
        using var p = Process.Start(psi)!; var o = p.StandardOutput.ReadToEnd(); p.WaitForExit(); return o;
    }
}

// one at a time: ProcessRunner.TerminateAll() cancels every active runner of the process, including another test's
[Collection("Processes")]
public class ProcessRunnerTests
{
    [Fact]
    public async Task ReadsNdjsonEventsFromStdoutAndTheExitCode()
    {
        var (exe, args) = Sh.Of("""echo '{"event":"progress","stage":"mask","pct":10}'; echo 'noise'; echo '{"event":"done","outputs":["x"],"elapsed_s":1}'""",
                                """Write-Output '{"event":"progress","stage":"mask","pct":10}'; Write-Output 'noise'; Write-Output '{"event":"done","outputs":["x"],"elapsed_s":1}'""");
        var events = new List<JobEvent>();
        var o = await new ProcessRunner(exe, args).RunAsync(events.Add);
        Assert.Equal(0, o.ExitCode); Assert.False(o.Cancelled);
        Assert.Equal(new[] { EventKind.Progress, EventKind.Done }, events.Select(e => e.Kind));  // the noise line is not an event
    }

    [Fact]
    public async Task CapturesStdoutForFileeAndKeepsTheStderrTail()
    {
        var (exe, args) = Sh.Of("echo '{\"files\":[]}'; echo oops 1>&2; exit 3", "Write-Output '{\"files\":[]}'; [Console]::Error.WriteLine('oops'); exit 3");
        var o = await new ProcessRunner(exe, args, captureStdout: true).RunAsync(_ => { });
        Assert.Equal(3, o.ExitCode); Assert.Contains("\"files\"", o.Stdout); Assert.Contains("oops", o.StderrTail);
    }

    [Fact]
    public async Task MissingProgramThrowsSoTheCallerCanExplain()
    {
        await Assert.ThrowsAnyAsync<Exception>(() => new ProcessRunner(Path.Combine(Path.GetTempPath(), "no-such-program-xyz"), Array.Empty<string>()).RunAsync(_ => { }));
    }

    [Fact]
    public async Task CancelKillsTheChildAndItsChildrenQuicklyAndLeavesNoZombie()
    {
        var (exe, args) = Sh.Of("sleep 61.37 & wait", "Start-Process -Wait -NoNewWindow ping -ArgumentList '-n','61','127.0.0.1'");
        var before = Sh.Alive();
        var runner = new ProcessRunner(exe, args);
        var run = runner.RunAsync(_ => { });
        for (var i = 0; i < 100 && Sh.Alive() <= before; i++) await Task.Delay(100);  // wait for the grandchild to exist
        Assert.True(Sh.Alive() > before, "the grandchild never started");
        var sw = Stopwatch.StartNew();
        runner.Cancel();
        var o = await run.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.True(o.Cancelled && o.ExitCode is null);
        for (var i = 0; i < 50 && Sh.Alive() > before; i++) await Task.Delay(100);
        Assert.Equal(before, Sh.Alive());
        Assert.True(sw.Elapsed < TimeSpan.FromSeconds(6), $"cancel took {sw.Elapsed}");
    }

    [Fact]
    public async Task ACancelBeforeStartNeverStartsAnything()
    {
        var (exe, args) = Sh.Of("sleep 61.37", "Start-Sleep 61");
        var r = new ProcessRunner(exe, args);
        r.Cancel();
        var o = await r.RunAsync(_ => { });
        Assert.True(o.Cancelled); Assert.Null(r.Pid);
    }
}

// one at a time: ProcessRunner.TerminateAll() cancels every active runner of the process, including another test's
[Collection("Processes")]
public class JobObjectTests
{
    static Process StartTree()
    {
        var (exe, args) = Sh.Of("sleep 61.37 & wait", "Start-Process -Wait -NoNewWindow ping -ArgumentList '-n','61','127.0.0.1'");
        var psi = new ProcessStartInfo(exe) { UseShellExecute = false, CreateNoWindow = true };
        foreach (var a in args) psi.ArgumentList.Add(a);
        return Process.Start(psi)!;
    }

    static async Task<bool> Until(Func<bool> cond, int ms = 10000) { for (var t = 0; t < ms && !cond(); t += 50) await Task.Delay(50); return cond(); }

    [WindowsFact]
    public async Task TerminateKillsParentAndGrandchildAndTheJobIsEmpty()
    {
        using var job = JobObject.TryCreate()!;
        Assert.NotNull(job);
        var p = StartTree();
        Assert.True(job.Assign(p));
        Assert.True(await Until(() => job.ActiveProcesses >= 2), "powershell + ping should both be in the job");
        job.Terminate();
        Assert.True(await Until(() => job.ActiveProcesses == 0, 5000));
        Assert.True(p.WaitForExit(5000));
    }

    [WindowsFact]
    public async Task ClosingTheLastHandleKillsEverythingInIt()
    {
        var before = Process.GetProcessesByName("ping").Length;
        var job = JobObject.TryCreate()!;
        var p = StartTree();
        job.Assign(p);
        Assert.True(await Until(() => Process.GetProcessesByName("ping").Length > before));
        job.Dispose();  // KILL_ON_JOB_CLOSE: what happens when the app crashes
        Assert.True(p.WaitForExit(5000));
        Assert.True(await Until(() => Process.GetProcessesByName("ping").Length == before, 5000));
    }

    [WindowsFact]
    public async Task TheAppJobMakesEveryChildDieWithTheApp()
    {
        // a child started after ProtectApp is inside the app's job as well as its own: a process outside ever escaping would be a zombie
        ProcessRunner.ProtectApp();
        var before = Process.GetProcessesByName("ping").Length;
        var (exe, args) = Sh.Of("", "Start-Process -Wait -NoNewWindow ping -ArgumentList '-n','61','127.0.0.1'");
        var r = new ProcessRunner(exe, args);
        var run = r.RunAsync(_ => { });
        Assert.True(await Until(() => Process.GetProcessesByName("ping").Length > before));
        ProcessRunner.TerminateAll();
        var o = await run.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.True(o.Cancelled);
        Assert.True(await Until(() => Process.GetProcessesByName("ping").Length == before, 5000));
    }
}
