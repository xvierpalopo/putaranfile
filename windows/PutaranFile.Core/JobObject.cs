using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace PutaranFile.Core;

/// <summary>A Win32 Job Object with <c>JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE</c>: every process put into it (and everything those start: python → ffmpeg, filee → ffmpeg)
/// dies when <see cref="Terminate"/> is called or the last handle closes, even if the app itself crashes. This is what makes Cancel and Exit leave 0 zombies.</summary>
[SupportedOSPlatform("windows")]
public sealed class JobObject : IDisposable
{
    const int ExtendedLimitInformation = 9, BasicAccountingInformation = 1;
    const uint KillOnJobClose = 0x2000;

    [StructLayout(LayoutKind.Sequential)] struct BasicLimit
    {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit; public uint LimitFlags; public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit; public UIntPtr Affinity; public uint PriorityClass, SchedulingClass;
    }
    [StructLayout(LayoutKind.Sequential)] struct IoCounters { public ulong Read, Write, Other, ReadBytes, WriteBytes, OtherBytes; }
    [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit
    {
        public BasicLimit Basic; public IoCounters Io; public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
    [StructLayout(LayoutKind.Sequential)] struct Accounting
    {
        public long TotalUserTime, TotalKernelTime, ThisPeriodTotalUserTime, ThisPeriodTotalKernelTime;
        public uint TotalPageFaultCount, TotalProcesses, ActiveProcesses, TotalTerminatedProcesses;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateJobObjectW(IntPtr attrs, string? name);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int cls, IntPtr info, uint size);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool QueryInformationJobObject(IntPtr job, int cls, IntPtr info, uint size, IntPtr ret);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool TerminateJobObject(IntPtr job, uint exitCode);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();

    IntPtr _h;

    JobObject(IntPtr h) { _h = h; }

    /// <summary>A new job that kills its processes when closed. Null if Windows refuses (the caller then falls back to killing the process tree).</summary>
    public static JobObject? TryCreate()
    {
        var h = CreateJobObjectW(IntPtr.Zero, null);
        if (h == IntPtr.Zero) return null;
        var info = new ExtendedLimit { Basic = new BasicLimit { LimitFlags = KillOnJobClose } };
        var size = Marshal.SizeOf<ExtendedLimit>();
        var buf = Marshal.AllocHGlobal(size);
        try
        {
            Marshal.StructureToPtr(info, buf, false);
            if (SetInformationJobObject(h, ExtendedLimitInformation, buf, (uint)size)) return new JobObject(h);
        }
        finally { Marshal.FreeHGlobal(buf); }
        CloseHandle(h);
        return null;
    }

    /// <summary>Puts the whole app into a kill-on-close job: anything it spawns, directly or not, dies with it even after a crash (jobs nest on Windows 8+).</summary>
    public static JobObject? ProtectCurrentProcess()
    {
        var j = TryCreate();
        if (j is null) return null;
        if (AssignProcessToJobObject(j._h, GetCurrentProcess())) return j;
        j.Dispose();
        return null;
    }

    public bool Assign(System.Diagnostics.Process p) => _h != IntPtr.Zero && AssignProcessToJobObject(_h, p.Handle);

    /// <summary>Kills every process in the job, grandchildren included.</summary>
    public void Terminate() { if (_h != IntPtr.Zero) TerminateJobObject(_h, 1); }

    /// <summary>How many processes are still alive in the job (0 after a clean Cancel).</summary>
    public int ActiveProcesses
    {
        get
        {
            if (_h == IntPtr.Zero) return 0;
            var size = Marshal.SizeOf<Accounting>();
            var buf = Marshal.AllocHGlobal(size);
            try { return QueryInformationJobObject(_h, BasicAccountingInformation, buf, (uint)size, IntPtr.Zero) ? (int)Marshal.PtrToStructure<Accounting>(buf).ActiveProcesses : -1; }
            finally { Marshal.FreeHGlobal(buf); }
        }
    }

    public void Dispose() { if (_h != IntPtr.Zero) { CloseHandle(_h); _h = IntPtr.Zero; } }  // KILL_ON_JOB_CLOSE: anything still alive dies here
}
