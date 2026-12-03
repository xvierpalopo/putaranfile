using System.Runtime.Versioning;

namespace PutaranFile.Core;

public readonly record struct Gpu(string Vendor, string Name);

/// <summary>What the install and the card should assume. <see cref="Vendor"/> is apple | nvidia | amd | intel | cpu (cpu when the user chose "CPU saja").</summary>
public sealed record HardwareInfo(string Vendor, string Name, IReadOnlyList<Gpu> Gpus)
{
    /// <summary>Where each kind of job runs, in the words of the Quick Setup card. Same choices as <c>smart_rembg/hardware.py</c>.</summary>
    public string[] Lines() => Vendor switch
    {
        "nvidia" => new[] { "Foto: GPU NVIDIA (CUDA, cadangan CPU)", "Video: GPU NVIDIA (PyTorch CUDA)", "Encoder: NVENC (h264_nvenc)" },
        "amd" => new[] { "Foto: GPU AMD (DirectML, cadangan CPU)", "Video: CPU (PyTorch CPU, paling ringan)", "Encoder: AMF (h264_amf)" },
        "intel" => new[] { "Foto: GPU Intel (DirectML, cadangan CPU)", "Video: CPU (PyTorch CPU, paling ringan)", "Encoder: Quick Sync (h264_qsv)" },
        _ => new[] { "Foto: CPU (ONNX Runtime)", "Video: CPU (PyTorch CPU)", "Encoder: x264 (CPU)" },
    };
}

/// <summary>Which Python packages the chosen profile needs on this hardware. One onnxruntime package per venv, ever (they share the module name).</summary>
public sealed record InstallPlan(string OnnxRuntime, string? TorchIndex)
{
    public const string TorchVersion = "torch==2.7.1", TorchVisionVersion = "torchvision==0.22.1";
}

public static class Hardware
{
    static readonly string[] Virtual = { "microsoft basic", "remote display", "parsec", "virtual", "vmware", "hyper-v", "citrix" };
    static readonly string[] Rank = { "nvidia", "amd", "intel" };  // a laptop with an Intel iGPU and an NVIDIA dGPU should use the NVIDIA one

    /// <summary>GPU adapter name -> vendor; null for virtual or unknown adapters. Mirrors <c>classify</c> in <c>smart_rembg/hardware.py</c>.</summary>
    public static string? Classify(string name)
    {
        var n = name.ToLowerInvariant();
        if (Virtual.Any(n.Contains)) return null;
        if (new[] { "nvidia", "geforce", "quadro", "rtx ", "gtx " }.Any(n.Contains)) return "nvidia";
        if (new[] { "amd", "radeon", "advanced micro" }.Any(n.Contains)) return "amd";
        return n.Contains("intel") ? "intel" : null;
    }

    public static HardwareInfo FromNames(IEnumerable<string> names, DeviceMode mode = DeviceMode.Auto)
    {
        var gpus = names.Select(n => (Vendor: Classify(n), Name: n)).Where(g => g.Vendor is not null).Select(g => new Gpu(g.Vendor!, g.Name))
            .OrderBy(g => Array.IndexOf(Rank, g.Vendor)).ToList();
        if (gpus.Count == 0 || mode == DeviceMode.Cpu) return new HardwareInfo("cpu", gpus.Count > 0 ? gpus[0].Name + " (tidak dipakai)" : "Tanpa GPU khusus", gpus);
        return new HardwareInfo(gpus[0].Vendor, gpus[0].Name, gpus);
    }

    [SupportedOSPlatform("windows")]
    static IEnumerable<string> AdapterNamesFromRegistry()
    {
        // every display adapter has a numbered key under the Display class: DriverDesc is the name Device Manager shows
        using var cls = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}");
        if (cls is null) yield break;
        foreach (var sub in cls.GetSubKeyNames().Where(s => s.Length == 4 && char.IsDigit(s[0])))
        {
            using var k = cls.OpenSubKey(sub);
            if (k?.GetValue("DriverDesc") is string d) yield return d;
        }
    }

    public static HardwareInfo Detect(DeviceMode mode = DeviceMode.Auto)
    {
        IEnumerable<string> names = Array.Empty<string>();
        if (OperatingSystem.IsWindows()) try { names = AdapterNamesFromRegistry().ToList(); } catch (Exception e) when (e is System.Security.SecurityException or UnauthorizedAccessException or IOException) { }
        return FromNames(names, mode);
    }

    /// <summary>NVIDIA + photo only: DirectML (no CUDA toolkit or cuDNN to install, runs on any DX12 GPU). NVIDIA + full: PyTorch's CUDA wheel brings its own CUDA
    /// libraries, so onnxruntime-gpu can use them too. AMD/Intel: DirectML for photos and the CPU wheel of PyTorch (torch-directml and ROCm on Windows are brittle and big).</summary>
    public static InstallPlan Plan(HardwareInfo hw, StorageProfile profile)
    {
        var torch = hw.Vendor == "nvidia" ? "https://download.pytorch.org/whl/cu126" : "https://download.pytorch.org/whl/cpu";
        var ort = hw.Vendor switch
        {
            "nvidia" => profile == StorageProfile.Full ? "onnxruntime-gpu==1.32.0" : "onnxruntime-directml==1.24.4",
            "amd" or "intel" => "onnxruntime-directml==1.24.4",
            _ => "onnxruntime==1.32.0",
        };
        return new InstallPlan(ort, profile == StorageProfile.Full ? torch : null);
    }
}
