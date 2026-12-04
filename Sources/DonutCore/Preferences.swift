import Foundation

// v0.4.0: what the Control Center edits. Pure value types: no AppKit, so the same rules are unit-tested and the C# port
// (windows/PutaranFile.Core/Preferences.cs) mirrors them name for name. Raw values are the persisted spelling: never rename.

/// Modifier keys as a plain bit set (AppKit's `NSEvent.ModifierFlags` is mapped to this at the edge).
public struct ModifierKeys: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = ModifierKeys(rawValue: 1), control = ModifierKeys(rawValue: 2), option = ModifierKeys(rawValue: 4), command = ModifierKeys(rawValue: 8)
}

/// What is held while dragging a file to open the Donut. `option` is the v0.3.0 behaviour and stays the default.
public enum DragModifier: String, CaseIterable, Codable, Sendable {
    case option, control, shift, command, controlOption

    public var keys: ModifierKeys {
        switch self {
        case .option: [.option]; case .control: [.control]; case .shift: [.shift]; case .command: [.command]; case .controlOption: [.control, .option]
        }
    }
    public var title: String {
        switch self {
        case .option: "⌥ Option"; case .control: "⌃ Control"; case .shift: "⇧ Shift"; case .command: "⌘ Command"; case .controlOption: "⌃⌥ Control + Option"
        }
    }
}

/// The key that turns the Donut between Side A and B. `none` = scroll wheel only, so a user who switches windows with Option+Tab never collides.
public enum FlipKey: String, CaseIterable, Codable, Sendable {
    case tab, space, e, none

    /// macOS virtual key code (Tab 48, Space 49, E 14).
    public var keyCode: UInt16? { switch self { case .tab: 48; case .space: 49; case .e: 14; case .none: nil } }
    public var title: String { switch self { case .tab: "Tab"; case .space: "Spasi"; case .e: "E"; case .none: "Tidak ada (Scroll saja)" } }
}

public enum GestureKey: Equatable, Sendable { case flip, cancel }

/// Dock size of the Donut. The ring is drawn at its normal size and scaled as a whole.
public enum DonutSize: String, CaseIterable, Codable, Sendable {
    case kecil, normal, besar
    public var title: String { rawValue.capitalized }
    public var scale: Double { switch self { case .kecil: 0.85; case .normal: 1; case .besar: 1.25 } }
}

public enum GlassClarity: String, CaseIterable, Codable, Sendable {
    case bening, seimbang
    public var title: String { self == .bening ? "Bening" : "Seimbang (Kontras Tinggi)" }
    public var hint: String {
        self == .bening ? "Kaca setipis mungkin: latar tetap kelihatan."
                        : "Kaca sedikit lebih pekat: label tetap terbaca di wallpaper ramai atau mode terang."
    }
}

public enum AccentChoice: String, CaseIterable, Codable, Sendable {
    case navy, mono, biru, ungu, hijau
    public var title: String { self == .navy ? "Navy (Bawaan)" : self == .mono ? "Monokrom" : rawValue.capitalized }
    /// 0xRRGGBB. Navy and monochrome flip to a light tint on a dark window, where the dark one would vanish.
    public func rgb(dark: Bool) -> UInt32 {
        switch self {
        case .navy: dark ? 0x8AA4FF : 0x1E3A8A
        case .mono: dark ? 0xE6E6EA : 0x2B2B30
        case .biru: dark ? 0x4DA3FF : 0x0A66E0
        case .ungu: dark ? 0xA78BFA : 0x7C3AED
        case .hijau: dark ? 0x34D27A : 0x1F9D55
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Codable, Sendable {
    case sistem, terang, gelap
    public var title: String { rawValue.capitalized }
}

public enum Gesture {
    static let escape: UInt16 = 53
}

extension AppSettings {
    /// Is a drag with `pressed` held a request for the Donut? Holding more than required still counts (v0.3.0: Option+Shift worked).
    public func triggers(with pressed: ModifierKeys) -> Bool { dragTriggerEnabled && pressed.isSuperset(of: dragModifier.keys) }

    /// What a key press does while the Donut is up. Esc always cancels; any other key, Tab included, is left alone unless it is the chosen flip key.
    public func keyAction(code: UInt16) -> GestureKey? {
        if code == Gesture.escape { return .cancel }
        return flipKey.keyCode == code ? .flip : nil
    }

    /// With no flip key the wheel is the only way to Side B, so it cannot be switched off.
    public var wheelFlips: Bool { scrollToFlipEnabled || flipKey == .none }

    /// "Tab atau scroll": what the Donut caption tells the user.
    public var flipWays: String {
        let key = flipKey == .none ? nil : flipKey.title
        switch (key, wheelFlips) {
        case (let k?, true): return "\(k) atau scroll"
        case (let k?, false): return k
        default: return "Scroll"
        }
    }
}

/// How the app was started, and what that means for its windows. `--background` is what Launch at Login passes (Windows registry Run value);
/// macOS `SMAppService.mainApp` cannot pass arguments, so the login-item launch event stands in for it.
public enum LaunchMode {
    public static let backgroundFlag = "--background"

    public static func isBackground(arguments: [String], loginItem: Bool) -> Bool { loginItem || arguments.contains(backgroundFlag) }
    /// Manual launches show the Control Center (unless the user turned that off); a background launch never does.
    public static func opensControlCenter(background: Bool, settings: AppSettings) -> Bool { !background && settings.openWindowOnManualLaunch }
    public static func showsInDock(windowOpen: Bool, settings: AppSettings) -> Bool { windowOpen || settings.showInDock }
    /// Closing the window: keep running as a menu bar app (true) or quit (false).
    public static func closeKeepsRunning(_ settings: AppSettings) -> Bool { settings.closeWindowToTray }
}

/// The six groups the Donut editor shows. Every `FileClass` belongs to exactly one (spreadsheets and presentations are "Dokumen").
public enum DonutCategory: String, CaseIterable, Codable, Sendable {
    case foto, video, pdf, dokumen, audio, arsip

    public var title: String { self == .pdf ? "PDF" : rawValue.capitalized }
    public var symbol: String {
        switch self { case .foto: "photo"; case .video: "film"; case .pdf: "doc.richtext"; case .dokumen: "doc.text"; case .audio: "waveform"; case .arsip: "archivebox" }
    }
    public var classes: [FileClass] {
        switch self {
        case .foto: [.photo]; case .video: [.video]; case .pdf: [.pdf]; case .audio: [.audio]; case .arsip: [.archive]
        case .dokumen: [.document, .text, .spreadsheet, .presentation]
        }
    }
    public static func of(_ c: FileClass) -> DonutCategory { allCases.first { $0.classes.contains(c) }! }

    /// Nothing here exists on disk: only the extension matters to the planner. Two PDFs, because Merge appears only for several.
    var sampleFiles: [URL] {
        let ext = ["foto": "jpg", "video": "mp4", "pdf": "pdf", "dokumen": "docx", "audio": "mp3", "arsip": "zip"][rawValue]!
        let one = URL(fileURLWithPath: "/putaranfile-preview/contoh.\(ext)")
        return self == .pdf ? [one, URL(fileURLWithPath: "/putaranfile-preview/contoh-2.pdf")] : [one]
    }

    /// Every Slice the category can show on `side`, as the default would lay it out and including the target the sample's own format would hide.
    /// This is what the Donut editor lists; the user's order and switches are applied on top by `DonutLayout`.
    public func editorSlices(side: Side, settings: AppSettings) -> [Slice] {
        var s = settings; s.usage = FormatUsage(); s.layout = DonutLayout()
        return SlicePlanner.rawSlices(side: side, files: sampleFiles, settings: s, allTargets: true)
    }
}

/// The user's order and switches per category. Slices are identified by `Slice.id`; order and "hidden" are per category rather than per face,
/// so Adaptive Ranking moving a format from Side B to A does not undo a choice.
public struct DonutLayout: Equatable, Codable, Sendable {
    public struct Entry: Equatable, Codable, Sendable {
        public var order: [String] = []
        public var hidden: [String] = []
        public init() {}
    }

    public private(set) var entries: [String: Entry] = [:]
    public init() {}

    public var isDefault: Bool { entries.isEmpty }
    public func isCustomized(_ c: DonutCategory) -> Bool { entries[c.rawValue] != nil }
    public func isHidden(_ id: String, in c: DonutCategory) -> Bool { entries[c.rawValue]?.hidden.contains(id) ?? false }

    /// Listed ids first in that order, everything else after them in its default order, hidden ones removed.
    /// If that would leave nothing, the face stays complete: a Donut with no Slice would never appear.
    public func apply(_ slices: [Slice], in c: DonutCategory) -> [Slice] {
        guard let e = entries[c.rawValue] else { return slices }
        let kept = ordered(slices, in: c).filter { !e.hidden.contains($0.id) }
        return kept.isEmpty ? slices : kept
    }

    /// Only the order: hidden Slices stay in the list (the editor shows them switched off).
    public func ordered(_ slices: [Slice], in c: DonutCategory) -> [Slice] {
        guard let e = entries[c.rawValue], !e.order.isEmpty else { return slices }
        let rank = Dictionary(e.order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return slices.enumerated().sorted { l, r in
            let a = rank[l.element.id] ?? Int.max, b = rank[r.element.id] ?? Int.max
            return a != b ? a < b : l.offset < r.offset
        }.map(\.element)
    }

    public mutating func setOrder(_ ids: [String], in c: DonutCategory) { edit(c) { $0.order = ids } }

    public mutating func setHidden(_ id: String, _ hidden: Bool, in c: DonutCategory) {
        edit(c) { e in
            e.hidden.removeAll { $0 == id }
            if hidden { e.hidden.append(id) }
        }
    }

    public mutating func reset(_ c: DonutCategory) { entries[c.rawValue] = nil }
    public mutating func resetAll() { entries = [:] }

    private mutating func edit(_ c: DonutCategory, _ change: (inout Entry) -> Void) {
        var e = entries[c.rawValue] ?? Entry()
        change(&e)
        entries[c.rawValue] = e.order.isEmpty && e.hidden.isEmpty ? nil : e
    }
}
