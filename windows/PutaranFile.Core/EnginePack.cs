namespace PutaranFile.Core;

// What the three engine packs (StorageProfile) mean for Remove BG. Same rules, same words as Sources/DonutCore/EnginePack.swift (docs/WINDOWS-SYNC.md §2.2).

/// <summary>Which AI engines are really on disk (in the app package or downloaded), whatever pack is chosen.</summary>
public readonly record struct InstalledEngines(bool Photo, bool Video)
{
    public static readonly InstalledEngines All = new(true, true);
}

/// <summary>Where Remove BG may be offered (Donut, action chips, the Explorer menu): the chosen pack allows it AND its engine is installed.
/// A smaller pack hides what it does not include even when the files are still on disk; a bigger pack whose engine is not there yet hides it too, so a Slice never leads to "belum terpasang".</summary>
public readonly record struct RemoveBgAccess(bool Photo, bool Video)
{
    public static readonly RemoveBgAccess All = new(true, true), None = new(false, false);

    public bool Allows(Media m) => m == Media.Photo ? Photo : Video;

    /// <summary>What the pack alone permits (every engine assumed installed): previews, and the default of <see cref="SlicePlanner"/>.</summary>
    public static RemoveBgAccess Tier(StorageProfile p) => new(p.Rank() >= StorageProfile.Photo.Rank(), p.Rank() >= StorageProfile.Full.Rank());

    public static RemoveBgAccess Resolve(StorageProfile p, InstalledEngines installed) { var t = Tier(p); return new(t.Photo && installed.Photo, t.Video && installed.Video); }

    /// <summary>Why Remove BG for <paramref name="m"/> is not offered, in words; null when it is.</summary>
    public static string? WhyNot(Media m, StorageProfile p, InstalledEngines installed)
    {
        var need = m == Media.Photo ? StorageProfile.Photo : StorageProfile.Full; var name = m == Media.Photo ? "Foto" : "Video";
        if (p.Rank() < need.Rank()) return $"Remove BG {name} butuh paket “{need.Title()}”. Ganti di Engine & Tentang.";
        return (m == Media.Photo ? installed.Photo : installed.Video) ? null : $"AI Hapus Latar {name} belum terpasang. Tekan Siapkan Engine di Beranda.";
    }
}
