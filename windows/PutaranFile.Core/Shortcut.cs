namespace PutaranFile.Core;

/// <summary>A global keyboard shortcut: at least one of Ctrl / Alt / Shift plus one key. Stored as text ("Ctrl+Shift+Space") in settings.json; anything that does not parse falls back to <see cref="Default"/>.</summary>
public readonly record struct Shortcut(HeldKeys Mods, int Vk)
{
    public static readonly Shortcut Default = new(HeldKeys.Control | HeldKeys.Shift, 0x20);  // Ctrl + Shift + Space (Ctrl+Alt+Space belongs to Claude Desktop's Quick Entry)

    const uint ModAlt = 1, ModControl = 2, ModShift = 4, ModNoRepeat = 0x4000;

    static readonly (string Name, int Vk)[] Named =
    {
        ("Space", 0x20), ("Enter", 0x0D), ("Insert", 0x2D), ("Delete", 0x2E), ("Home", 0x24), ("End", 0x23), ("PageUp", 0x21), ("PageDown", 0x22),
        ("Up", 0x26), ("Down", 0x28), ("Left", 0x25), ("Right", 0x27), ("Tab", 0x09),
    };

    /// <summary>The key's name, or null when it cannot be used (modifiers, Esc, unknown keys).</summary>
    public static string? KeyName(int vk)
    {
        if (vk is >= 0x41 and <= 0x5A) return ((char)vk).ToString();                 // A-Z
        if (vk is >= 0x30 and <= 0x39) return ((char)vk).ToString();                 // 0-9
        if (vk is >= 0x70 and <= 0x87) return "F" + (vk - 0x6F);                     // F1-F24
        foreach (var (n, v) in Named) if (v == vk) return n;
        return null;
    }

    static int? VkOf(string name)
    {
        if (name.Length == 1 && char.ToUpperInvariant(name[0]) is var c && (c is >= 'A' and <= 'Z' || c is >= '0' and <= '9')) return c;
        if (name.Length is 2 or 3 && (name[0] is 'F' or 'f') && int.TryParse(name.AsSpan(1), out var f) && f is >= 1 and <= 24) return 0x6F + f;
        foreach (var (n, v) in Named) if (n.Equals(name, StringComparison.OrdinalIgnoreCase)) return v;
        return null;
    }

    /// <summary>A shortcut from a pressed key and the modifiers held with it; null if it would be unusable (no modifier, or a key that cannot be bound).</summary>
    public static Shortcut? From(HeldKeys mods, int vk) => mods != HeldKeys.None && KeyName(vk) is not null ? new Shortcut(mods, vk) : null;

    public static bool TryParse(string? text, out Shortcut shortcut)
    {
        shortcut = Default;
        if (string.IsNullOrWhiteSpace(text)) return false;
        var parts = text.Split('+', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 2) return false;
        var mods = HeldKeys.None;
        foreach (var p in parts[..^1])
        {
            if (p.Equals("Ctrl", StringComparison.OrdinalIgnoreCase) || p.Equals("Control", StringComparison.OrdinalIgnoreCase)) mods |= HeldKeys.Control;
            else if (p.Equals("Alt", StringComparison.OrdinalIgnoreCase)) mods |= HeldKeys.Alt;
            else if (p.Equals("Shift", StringComparison.OrdinalIgnoreCase)) mods |= HeldKeys.Shift;
            else return false;
        }
        if (VkOf(parts[^1]) is not { } vk || From(mods, vk) is not { } ok) return false;
        shortcut = ok; return true;
    }

    /// <summary>"Ctrl+Alt+Space": Ctrl, Alt, Shift, then the key.</summary>
    public override string ToString()
    {
        var l = new List<string>();
        if (Mods.HasFlag(HeldKeys.Control)) l.Add("Ctrl");
        if (Mods.HasFlag(HeldKeys.Alt)) l.Add("Alt");
        if (Mods.HasFlag(HeldKeys.Shift)) l.Add("Shift");
        l.Add(KeyName(Vk) ?? "?");
        return string.Join("+", l);
    }

    /// <summary>The fsModifiers argument of RegisterHotKey (MOD_NOREPEAT included: holding the keys does not fire again and again).</summary>
    public uint Win32Modifiers => (Mods.HasFlag(HeldKeys.Alt) ? ModAlt : 0) | (Mods.HasFlag(HeldKeys.Control) ? ModControl : 0) | (Mods.HasFlag(HeldKeys.Shift) ? ModShift : 0) | ModNoRepeat;
}
