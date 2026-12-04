import Foundation

/// A global keyboard shortcut: at least one modifier plus one key. Stored as text ("Ctrl+Shift+Space") in UserDefaults, the same spelling the Windows app
/// writes; anything that does not parse falls back to `Shortcut.default`. Pure: the Carbon registration and the system conflict check live in the app target.
public struct Shortcut: Equatable, Sendable {
    public let mods: ModifierKeys
    /// macOS virtual key code (ANSI layout positions, which is what Carbon hot keys use).
    public let keyCode: UInt16

    /// Ctrl + Shift + Space (Ctrl+Option+Space belongs to other launchers, Cmd+Space to Spotlight, Ctrl+Space to the input-source switch).
    public static let `default` = Shortcut(mods: [.control, .shift], keyCode: 49)

    private static let letters: [(String, UInt16)] = [
        ("A", 0), ("S", 1), ("D", 2), ("F", 3), ("H", 4), ("G", 5), ("Z", 6), ("X", 7), ("C", 8), ("V", 9), ("B", 11), ("Q", 12), ("W", 13), ("E", 14),
        ("R", 15), ("Y", 16), ("T", 17), ("O", 31), ("U", 32), ("I", 34), ("P", 35), ("L", 37), ("J", 38), ("K", 40), ("N", 45), ("M", 46),
    ]
    private static let digits: [(String, UInt16)] = [
        ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("9", 25), ("7", 26), ("8", 28), ("0", 29),
    ]
    private static let punctuation: [(String, UInt16)] = [
        ("=", 24), ("-", 27), ("]", 30), ("[", 33), ("'", 39), (";", 41), ("\\", 42), (",", 43), ("/", 44), (".", 47), ("`", 50),
    ]
    private static let functionKeys: [(String, UInt16)] = [
        ("F1", 122), ("F2", 120), ("F3", 99), ("F4", 118), ("F5", 96), ("F6", 97), ("F7", 98), ("F8", 100), ("F9", 101), ("F10", 109), ("F11", 103), ("F12", 111),
        ("F13", 105), ("F14", 107), ("F15", 113), ("F16", 106), ("F17", 64), ("F18", 79), ("F19", 80), ("F20", 90),
    ]
    private static let named: [(String, UInt16)] = [
        ("Space", 49), ("Return", 36), ("Tab", 48), ("Delete", 51), ("ForwardDelete", 117), ("Home", 115), ("End", 119), ("PageUp", 116), ("PageDown", 121),
        ("Left", 123), ("Right", 124), ("Down", 125), ("Up", 126),
    ]
    private static let table: [(String, UInt16)] = letters + digits + punctuation + functionKeys + named

    /// The key's name, or nil when it cannot be bound (modifier keys, Esc, anything unknown).
    public static func keyName(_ code: UInt16) -> String? { table.first { $0.1 == code }?.0 }

    private static func keyCode(named name: String) -> UInt16? {
        let n = name.trimmingCharacters(in: .whitespaces)
        return table.first { $0.0.caseInsensitiveCompare(n) == .orderedSame }?.1
    }

    /// Keys that type a character: Shift alone with one of these would swallow every capital letter in every app.
    private static func types(_ code: UInt16) -> Bool { (letters + digits + punctuation).contains { $0.1 == code } || code == 49 }

    /// A shortcut from a pressed key and the modifiers held with it; nil if it would be unusable: no modifier, a key that cannot be bound,
    /// or Shift as the only modifier on a key that types a character.
    public static func from(mods: ModifierKeys, keyCode: UInt16) -> Shortcut? {
        guard !mods.isEmpty, keyName(keyCode) != nil else { return nil }
        if mods == .shift, types(keyCode) { return nil }
        return Shortcut(mods: mods, keyCode: keyCode)
    }

    /// Why `from` would refuse, in words for the recorder; nil = it would be accepted.
    public static func rejection(mods: ModifierKeys, keyCode: UInt16) -> String? {
        if mods.isEmpty { return "Pintasan harus memakai tombol modifier (⌃ ⌥ ⇧ ⌘) bersama satu tombol." }
        if keyName(keyCode) == nil { return "Tombol itu tidak bisa dipakai. Pilih huruf, angka, F1–F20, Spasi, atau tombol panah." }
        if mods == .shift, types(keyCode) { return "Shift saja akan menghalangi pengetikan huruf besar di semua app. Tambahkan ⌃, ⌥, atau ⌘." }
        return nil
    }

    /// Accepts "Ctrl+Shift+Space", "control + option + k", "Cmd+Shift+5": modifiers first, then the key.
    public static func parse(_ text: String?) -> Shortcut? {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let parts = text.split(separator: "+", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }
        var mods: ModifierKeys = []
        for p in parts.dropLast() {
            switch p.lowercased() {
            case "ctrl", "control": mods.insert(.control)
            case "option", "opt", "alt": mods.insert(.option)
            case "shift": mods.insert(.shift)
            case "cmd", "command": mods.insert(.command)
            default: return nil
            }
        }
        guard let code = keyCode(named: parts[parts.count - 1]) else { return nil }
        return from(mods: mods, keyCode: code)
    }

    /// "Ctrl+Option+Shift+Cmd+Key", always in that order (what `parse` reads back).
    public var text: String { (modNames + [Self.keyName(keyCode) ?? "?"]).joined(separator: "+") }
    private var modNames: [String] {
        var l: [String] = []
        if mods.contains(.control) { l.append("Ctrl") }
        if mods.contains(.option) { l.append("Option") }
        if mods.contains(.shift) { l.append("Shift") }
        if mods.contains(.command) { l.append("Cmd") }
        return l
    }

    /// The key caps the recorder draws: ["⌃", "⇧", "Space"].
    public var parts: [String] {
        var l: [String] = []
        if mods.contains(.control) { l.append("⌃") }
        if mods.contains(.option) { l.append("⌥") }
        if mods.contains(.shift) { l.append("⇧") }
        if mods.contains(.command) { l.append("⌘") }
        return l + [Self.keyName(keyCode) ?? "?"]
    }
    /// "⌃⇧Space": macOS's own way of writing a shortcut.
    public var symbols: String { parts.joined() }

    /// Carbon's modifier mask for `RegisterEventHotKey` (cmdKey 0x100, shiftKey 0x200, optionKey 0x800, controlKey 0x1000).
    public var carbonModifiers: UInt32 {
        (mods.contains(.command) ? 0x100 : 0) | (mods.contains(.shift) ? 0x200 : 0) | (mods.contains(.option) ? 0x800 : 0) | (mods.contains(.control) ? 0x1000 : 0)
    }

    // MARK: well-known collisions

    /// Shortcuts macOS and nearly every app already use. A pure list (the app target also asks the system which symbolic hot keys are enabled).
    /// The answer is a warning, not a refusal: the user may have switched the system one off.
    public var knownConflict: String? {
        let key = Self.keyName(keyCode) ?? ""
        func hit(_ m: ModifierKeys, _ k: String) -> Bool { mods == m && key == k }
        let table: [(ModifierKeys, String, String)] = [
            ([.command], "Space", "Spotlight"), ([.control], "Space", "Ganti sumber input"), ([.control, .option], "Space", "Sumber input berikutnya"),
            ([.control, .command], "Space", "Emoji & simbol"), ([.command, .option], "Space", "Pencarian Finder"),
            ([.command], "Tab", "Berpindah app"), ([.command, .shift], "Tab", "Berpindah app (mundur)"), ([.command], "`", "Berpindah jendela app"),
            ([.command, .shift], "3", "Tangkapan layar"), ([.command, .shift], "4", "Tangkapan layar area"), ([.command, .shift], "5", "Perekam layar"),
            ([.command], "Q", "Keluar dari app"), ([.command], "W", "Tutup jendela"), ([.command], "H", "Sembunyikan app"), ([.command], "M", "Minimalkan jendela"),
            ([.command], "C", "Salin"), ([.command], "V", "Tempel"), ([.command], "X", "Potong"), ([.command], "Z", "Urungkan"), ([.command], "A", "Pilih semua"),
            ([.command], ",", "Pengaturan app"), ([.control], "Up", "Mission Control"), ([.control], "Down", "Exposé app"),
            ([.control], "Left", "Pindah desktop"), ([.control], "Right", "Pindah desktop"),
        ]
        if let t = table.first(where: { hit($0.0, $0.1) }) { return "Bentrok dengan \(t.2) (\(symbols))." }
        if mods == .command, key.count == 1, key.first!.isLetter || key.first!.isNumber {
            return "⌘ + huruf dipakai menu hampir semua app (\(symbols)). Tambahkan ⇧, ⌥, atau ⌃."
        }
        return nil
    }
}
