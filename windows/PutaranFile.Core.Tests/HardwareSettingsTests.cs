using System.Text.Json;
using PutaranFile.Core;
using Xunit;

namespace PutaranFile.Core.Tests;

public class HardwareTests
{
    [Theory]
    [InlineData("NVIDIA GeForce RTX 4060 Laptop GPU", "nvidia")] [InlineData("Quadro T1000", "nvidia")] [InlineData("AMD Radeon(TM) Graphics", "amd")]
    [InlineData("Radeon RX 7800 XT", "amd")] [InlineData("Intel(R) UHD Graphics 770", "intel")] [InlineData("Intel(R) Arc(TM) A750", "intel")]
    [InlineData("Microsoft Basic Render Driver", null)] [InlineData("Parsec Virtual Display Adapter", null)] [InlineData("Something Else", null)]
    public void ClassifiesLikeSmartRembg(string name, string? vendor) => Assert.Equal(vendor, Hardware.Classify(name));  // same table as tests/test_hardware.py

    [Fact]
    public void ADiscreteGpuBeatsAnIntegratedOne()
    {
        var hw = Hardware.FromNames(new[] { "Intel(R) UHD Graphics", "NVIDIA GeForce GTX 1650" });
        Assert.Equal("nvidia", hw.Vendor); Assert.Equal(new[] { "nvidia", "intel" }, hw.Gpus.Select(g => g.Vendor));
    }

    [Fact]
    public void CpuOnlyAndTheCpuOverrideIgnoreTheGpu()
    {
        Assert.Equal("cpu", Hardware.FromNames(new[] { "Microsoft Basic Render Driver" }).Vendor);
        Assert.Equal("cpu", Hardware.FromNames(Array.Empty<string>()).Vendor);
        var forced = Hardware.FromNames(new[] { "NVIDIA GeForce RTX 4090" }, DeviceMode.Cpu);
        Assert.Equal("cpu", forced.Vendor); Assert.Single(forced.Gpus);  // still reported, not used
        Assert.All(forced.Lines(), l => Assert.Contains("CPU", l));
    }

    [Theory]
    // vendor, profile, onnxruntime package, torch index
    [InlineData("nvidia", StorageProfile.Photo, "onnxruntime-directml==1.24.4", null)]            // photo only: no CUDA toolkit needed
    [InlineData("nvidia", StorageProfile.Full, "onnxruntime-gpu==1.32.0", "https://download.pytorch.org/whl/cu126")]
    [InlineData("amd", StorageProfile.Photo, "onnxruntime-directml==1.24.4", null)]
    [InlineData("amd", StorageProfile.Full, "onnxruntime-directml==1.24.4", "https://download.pytorch.org/whl/cpu")]  // never torch-directml / ROCm
    [InlineData("intel", StorageProfile.Full, "onnxruntime-directml==1.24.4", "https://download.pytorch.org/whl/cpu")]
    [InlineData("cpu", StorageProfile.Photo, "onnxruntime==1.32.0", null)]
    [InlineData("cpu", StorageProfile.Full, "onnxruntime==1.32.0", "https://download.pytorch.org/whl/cpu")]
    public void InstallPlanInstallsExactlyOneOnnxRuntimeAndOnlyTheTorchWheelTheGpuNeeds(string vendor, StorageProfile p, string ort, string? index)
    {
        var plan = Hardware.Plan(new HardwareInfo(vendor, "x", Array.Empty<Gpu>()), p);
        Assert.Equal((ort, index), (plan.OnnxRuntime, plan.TorchIndex));
    }

    [Fact]
    public void CoreProfileNeedsNoPython()
    {
        using var t = new TempDir();
        var st = Setup.Status(StorageProfile.Core, t.Env);
        Assert.Equal(new[] { EnginePart.Filee, EnginePart.Ffmpeg }, st.Items.Select(i => i.Part));
        Assert.False(st.CanPrepare is false && !st.IsOk(EnginePart.Filee));  // filee missing: there is something to download
        Assert.True(st.CanPrepare);
    }

    [Fact]
    public void ProfileRequirementFilesNeverMixOnnxRuntimePackages()
    {
        // the lock files list NO onnxruntime at all: the app adds exactly one (they share the module name)
        var root = FindRepoFile("tools/smart-rembg/requirements.photo.lock.txt");
        foreach (var f in new[] { root, root.Replace("photo", "video") })
        {
            var pins = string.Join("\n", File.ReadAllLines(f).Where(l => !l.StartsWith('#')));
            Assert.DoesNotContain("onnxruntime", pins); Assert.DoesNotContain("torch", pins);
        }
    }

    internal static string FindRepoFile(string rel)
    {
        for (var d = new DirectoryInfo(AppContext.BaseDirectory); d is not null; d = d.Parent)
            if (File.Exists(Path.Combine(d.FullName, rel))) return Path.Combine(d.FullName, rel);
        throw new FileNotFoundException(rel);
    }
}

public class SettingsTests
{
    [Fact]
    public void FirstRunIsNotOnboardedAndHasSmartDefaults()
    {
        using var t = new TempDir();
        var s = AppSettings.Load(t.Sub("settings.json"));
        Assert.False(s.HasCompletedOnboarding);
        Assert.Equal((StorageProfile.Photo, DeviceMode.Auto, CompressLevel.Seimbang, EdgeMode.Standar, VideoPreset.WebmAlpha, null), (s.Profile, s.Device, s.Compress, s.Edge, s.Video, s.OutputFolder));
    }

    [Fact]
    public void ChoicesSurviveARelaunch()
    {
        using var t = new TempDir();
        var path = t.Sub("sub", "settings.json");
        var s = new AppSettings { HasCompletedOnboarding = true, Profile = StorageProfile.Core, Device = DeviceMode.Cpu, Compress = CompressLevel.Kuat, Video = VideoPreset.Mp4Green, OutputFolder = @"D:\Hasil" };
        s.Usage.Record(FileClass.Photo, "webp");
        s.Save(path);
        var back = AppSettings.Load(path);
        Assert.True(back.HasCompletedOnboarding);
        Assert.Equal((StorageProfile.Core, DeviceMode.Cpu, CompressLevel.Kuat, VideoPreset.Mp4Green, @"D:\Hasil"), (back.Profile, back.Device, back.Compress, back.Video, back.OutputFolder));
        Assert.Equal(1, back.Usage.Count(FileClass.Photo, "webp"));
        Assert.Contains("\"hasCompletedOnboarding\": true", File.ReadAllText(path));  // the flag the spec names
    }

    [Fact]
    public void ACorruptFileGivesDefaultsAndAPcSetUpBeforeStartsOnItsRealProfile()
    {
        using var t = new TempDir();
        File.WriteAllText(t.Sub("settings.json"), "{ not json");
        Assert.Equal(StorageProfile.Full, AppSettings.Load(t.Sub("settings.json"), StorageProfile.Full).Profile);
        Assert.Equal(StorageProfile.Full, AppSettings.Load(t.Sub("missing.json"), StorageProfile.Full).Profile);
        File.WriteAllText(t.Sub("old.json"), """{"compress":"kuat"}""");  // saved before profiles existed
        Assert.Equal(StorageProfile.Full, AppSettings.Load(t.Sub("old.json"), StorageProfile.Full).Profile);
        File.WriteAllText(t.Sub("chosen.json"), """{"profile":"core"}""");  // an explicit choice always wins
        Assert.Equal(StorageProfile.Core, AppSettings.Load(t.Sub("chosen.json"), StorageProfile.Full).Profile);
        File.WriteAllText(t.Sub("bad.json"), """{"video":99}""");
        Assert.Equal(VideoPreset.WebmAlpha, AppSettings.Load(t.Sub("bad.json")).Video);
    }
}

public class ExplorerMenuTests
{
    sealed class FakeRegistry : IRegistry
    {
        public readonly Dictionary<string, string> Values = new();
        public void SetValue(string keyPath, string? name, string value) => Values[keyPath + "|" + name] = value;
        public string? GetValue(string keyPath, string? name) => Values.GetValueOrDefault(keyPath + "|" + name);
        public void DeleteTree(string keyPath) { foreach (var k in Values.Keys.Where(k => k.StartsWith(keyPath)).ToList()) Values.Remove(k); }
        public void DeleteValue(string keyPath, string name) => Values.Remove(keyPath + "|" + name);
    }

    static readonly string Exe = Path.Combine(Path.GetTempPath(), "Program Files (x86)", "Put & Co", "PutaranFile.exe");  // spaces, & and parentheses on purpose

    [Fact]
    public void InstallsAClassicVerbForImagesAndVideosUnderHkcuOnly()
    {
        var reg = new FakeRegistry();
        ExplorerMenu.Install(reg, Exe);
        Assert.All(reg.Values.Keys, k => Assert.StartsWith(@"Software\Classes\SystemFileAssociations\", k));  // HKCU\Software\Classes: no HKLM, no admin
        Assert.Equal(new[] { "image", "video" }, ExplorerMenu.Keys().Select(k => k.Split('\\')[3]));
        foreach (var k in ExplorerMenu.Keys())
        {
            Assert.Equal("Remove BG Pro (PutaranFile)", reg.GetValue(k, null));
            Assert.Equal($"\"{Exe}\" --removebg \"%1\"", reg.GetValue(k + @"\command", null));
        }
        Assert.True(ExplorerMenu.IsInstalled(reg));
    }

    [Fact]
    public void IsIdempotentAndUninstallRemovesEverything()
    {
        var reg = new FakeRegistry();
        ExplorerMenu.Install(reg, Exe); var once = reg.Values.ToDictionary(x => x.Key, x => x.Value);
        ExplorerMenu.Install(reg, Exe);
        Assert.Equal(once, reg.Values);
        Assert.False(ExplorerMenu.Refresh(reg, Exe));  // already right: nothing is written
        Assert.True(ExplorerMenu.Refresh(reg, @"C:\Users\a b\AppData\Local\Programs\PutaranFile\PutaranFile.exe"));  // the portable copy was replaced by the installer
        Assert.All(ExplorerMenu.Keys(), k => Assert.Contains(@"\Programs\PutaranFile\", reg.GetValue(k + @"\command", null)));
        ExplorerMenu.Uninstall(reg);
        Assert.False(ExplorerMenu.Refresh(reg, Exe));  // never installs a menu the user did not ask for
        Assert.Empty(reg.Values); Assert.False(ExplorerMenu.IsInstalled(reg));
    }

    [Theory] [InlineData("relative/PutaranFile.exe")] [InlineData("/tmp/a\"b/PutaranFile.exe")] [InlineData("/tmp/100%/PutaranFile.exe")]
    public void RefusesAnApplicationPathThatCouldBreakTheCommandLine(string exe) => Assert.Throws<ArgumentException>(() => ExplorerMenu.Install(new FakeRegistry(), exe));

    [Fact]
    public void FilesFromTheCommandLineAreOnlyRealFilesAndAtMost200()
    {
        using var t = new TempDir();
        var a = t.File("a b&c %d.jpg"); var b = t.File("ü.mp4");
        Assert.Equal(new[] { a, b }, ExplorerMenu.FilesFromArgs(new[] { "--removebg", a, t.Sub("ghost.png"), b, "--other" }));
        Assert.Empty(ExplorerMenu.FilesFromArgs(new[] { a }));  // without --removebg nothing is queued
        Assert.Empty(ExplorerMenu.FilesFromArgs(new[] { "--removebg", t.Path }));  // a folder is not a file
        var many = Enumerable.Range(0, 250).Select(i => t.File($"m/{i}.jpg")).ToList();
        Assert.Equal(200, ExplorerMenu.FilesFromArgs(many.Prepend("--removebg")).Count);
    }
}
