using System.Runtime.Versioning;

namespace PutaranFile.Core;

/// <summary>Just enough of the registry for the Explorer menu (HKCU only: no admin, nothing machine-wide). Injected so the keys can be tested anywhere.</summary>
public interface IRegistry
{
    void SetValue(string keyPath, string? name, string value);
    string? GetValue(string keyPath, string? name);
    void DeleteTree(string keyPath);
    void DeleteValue(string keyPath, string name);
}

[SupportedOSPlatform("windows")]
public sealed class HkcuRegistry : IRegistry
{
    public void SetValue(string keyPath, string? name, string value) { using var k = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(keyPath); k.SetValue(name ?? "", value); }
    public string? GetValue(string keyPath, string? name) { using var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(keyPath); return k?.GetValue(name ?? "") as string; }
    public void DeleteTree(string keyPath) => Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(keyPath, throwOnMissingSubKey: false);
    public void DeleteValue(string keyPath, string name) { using var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(keyPath, writable: true); k?.DeleteValue(name, throwOnMissingValue: false); }
}

/// <summary>The "Remove BG Pro (PutaranFile)" item of the Explorer right-click menu, for images and videos. Classic verbs under
/// <c>HKCU\Software\Classes\SystemFileAssociations\{image|video}</c> (by perceived type: no list of extensions, and no <c>*</c> key that PowerShell treats as a wildcard).
/// Windows 11 shows classic verbs under "Show more options"; a first-level entry needs an MSIX package, which an unsigned portable app does not have.</summary>
public static class ExplorerMenu
{
    public const string Verb = "PutaranFileRemoveBG", Title = "Remove BG Pro (PutaranFile)";
    static readonly string[] PerceivedTypes = { "image", "video" };

    public static IEnumerable<string> Keys() => PerceivedTypes.Select(t => $@"Software\Classes\SystemFileAssociations\{t}\shell\{Verb}");

    /// <summary>One quoted argument per path: spaces, <c>&amp;</c>, <c>%</c>, <c>^</c> and non-ASCII characters in a file name stay inside the quotes, and the app takes its
    /// arguments straight from the process command line (never through cmd.exe).</summary>
    public static string CommandLine(string exe) => $"\"{exe}\" --removebg \"%1\"";

    internal static void CheckExe(string exe)
    {
        if (!Path.IsPathRooted(exe) || exe.Contains('"') || exe.Contains('%') || exe.IndexOfAny(new[] { '\r', '\n', '\0' }) >= 0)
            throw new ArgumentException($"Jalur aplikasi tidak aman untuk menu klik kanan: {exe}");
    }

    public static void Install(IRegistry reg, string exe)
    {
        CheckExe(exe);
        foreach (var key in Keys())
        {
            reg.SetValue(key, null, Title);
            reg.SetValue(key, "Icon", $"\"{exe}\",0");
            reg.SetValue(key + @"\command", null, CommandLine(exe));
        }
    }

    public static void Uninstall(IRegistry reg) { foreach (var key in Keys()) reg.DeleteTree(key); }

    /// <summary>The app was moved (a portable copy replaced by the installer, a renamed folder): point the menu at the exe that is running now. Returns whether anything changed.</summary>
    public static bool Refresh(IRegistry reg, string exe)
    {
        if (!IsInstalled(reg) || Keys().All(k => reg.GetValue(k + @"\command", null) == CommandLine(exe))) return false;
        Install(reg, exe);
        return true;
    }

    public static bool IsInstalled(IRegistry reg) => Keys().All(k => reg.GetValue(k + @"\command", null) is not null);

    /// <summary>The files an invocation of <c>PutaranFile.exe --removebg &lt;files…&gt;</c> carries: existing regular files only (a command line can come from anywhere), at most 200.</summary>
    public static List<string> FilesFromArgs(IEnumerable<string> args)
    {
        var l = args.ToList();
        var i = l.IndexOf("--removebg");
        return (i < 0 ? new List<string>() : l.Skip(i + 1).Where(a => !a.StartsWith("--")).Where(File.Exists).Take(200).ToList());
    }
}
