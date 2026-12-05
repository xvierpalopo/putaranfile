import Foundation

/// The knobs of the app. Dragging stays one click: the Job settings only pick the defaults behind it; the v0.4.0 ones (Control Center)
/// decide how the app starts, which keys open and turn the Donut, and how it looks. Every key added after v0.3.0 has the old behaviour
/// as its default, so an upgraded install reads its old values untouched.
public struct AppSettings: Equatable, Sendable {
    public var edge = EdgeMode.standar
    public var video = VideoPreset.hevcAlpha
    public var outputFolder: URL?  // nil = next to the source file
    public var compress = CompressLevel.seimbang
    public var usage = FormatUsage()  // what was chosen how often: the Donut's Side A follows it
    public var hasCompletedOnboarding = false  // First-Run Quick Setup was saved (or skipped) once
    public var profile = StorageProfile.photo  // what Siapkan Engine installs
    public var device = DeviceMode.auto  // `--device` of smart-rembg
    public var videoResolution = VideoResolution.asli  // v0.4.0: the size Kompres and video conversions aim for; Asli = untouched, as in v0.4.0

    // startup and window
    public var launchAtLogin = false
    public var openWindowOnManualLaunch = true  // a background launch never opens it, whatever this says
    public var showInDock = false  // the Dock icon is also shown while the Control Center is open
    public var closeWindowToTray = true  // closing the window keeps the menu bar app (and drag-to-Donut) running

    // gestures
    public var dragTriggerEnabled = true
    public var dragModifier = DragModifier.option
    public var dragButton = DragButton.left
    public var holdToOpenEnabled = false  // a pause is natural while dragging, so Hold-to-Open is opt-in
    public var holdToOpenMs = 450 { didSet { holdToOpenMs = min(max(holdToOpenMs, Self.holdRange.lowerBound), Self.holdRange.upperBound) } }
    public var dragDistance = 12 { didSet { dragDistance = min(max(dragDistance, Self.distanceRange.lowerBound), Self.distanceRange.upperBound) } }  // points before a press-and-move counts as a drag
    public var globalShortcutEnabled = false
    public var globalShortcut = Shortcut.default  // opens the Donut at the pointer for what is selected in Finder
    public var flipKey = FlipKey.tab
    public var scrollToFlipEnabled = true
    public var startSide = Side.a  // the face the Donut opens on

    public static let holdRange = 250...1000, distanceRange = 8...40

    // look
    public var donutSize = DonutSize.normal
    public var glassClarity = GlassClarity.bening
    public var accent = AccentChoice.ungu
    public var appearance = AppearanceMode.sistem
    public var layout = DonutLayout()  // per-category order and switches of the Donut's Slices

    public init(edge: EdgeMode = .standar, video: VideoPreset = .hevcAlpha, outputFolder: URL? = nil,
                compress: CompressLevel = .seimbang, usage: FormatUsage = FormatUsage(), hasCompletedOnboarding: Bool = false,
                profile: StorageProfile = .photo, device: DeviceMode = .auto) {
        self.edge = edge; self.video = video; self.outputFolder = outputFolder; self.compress = compress; self.usage = usage
        self.hasCompletedOnboarding = hasCompletedOnboarding; self.profile = profile; self.device = device
    }

    private enum Key { static let edge = "edgeMode", video = "videoPreset", folder = "outputFolder", compress = "compressLevel", usage = "formatUsage"
        static let onboarded = "hasCompletedOnboarding", profile = "storageProfile", device = "deviceMode"
        static let login = "launchAtLogin", openWindow = "openWindowOnManualLaunch", dock = "showInDock", closeToTray = "closeWindowToTray"
        static let dragOn = "dragTriggerEnabled", modifier = "dragModifier", flip = "flipKey", scroll = "scrollToFlipEnabled"
        static let button = "dragButton", holdOn = "holdToOpenEnabled", holdMs = "holdToOpenMs", distance = "dragDistance"
        static let shortcutOn = "globalShortcutEnabled", shortcut = "globalShortcut", startSide = "startSide", schema = "settingsSchema"
        static let videoRes = "videoResolution"
        static let size = "donutSize", clarity = "glassClarity", accent = "accentColor", appearance = "appearance", layout = "donutLayout" }

    /// Bumped when a stored value changes meaning. 1 (or absent) = v0.3.0 and the first v0.4.0 dev builds, 2 = purple default accent and the gesture keys.
    public static let schema = 2

    /// `installed`: what is already on disk, so a Mac that was set up before profiles existed starts on its real profile.
    public static func load(_ d: UserDefaults = .standard, installed: StorageProfile? = nil) -> AppSettings {
        func flag(_ k: String, _ fallback: Bool) -> Bool { d.object(forKey: k) as? Bool ?? fallback }  // `bool(forKey:)` would turn "missing" into false
        func number(_ k: String, _ fallback: Int) -> Int { d.object(forKey: k) as? Int ?? fallback }
        func pick<T: RawRepresentable>(_ k: String, _ fallback: T) -> T where T.RawValue == String { d.string(forKey: k).flatMap(T.init(rawValue:)) ?? fallback }
        var s = AppSettings(edge: d.string(forKey: Key.edge).flatMap(EdgeMode.init) ?? .standar,
                 video: d.string(forKey: Key.video).flatMap(VideoPreset.init) ?? .hevcAlpha,
                 outputFolder: d.string(forKey: Key.folder).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) },
                 compress: d.string(forKey: Key.compress).flatMap(CompressLevel.init) ?? .seimbang,
                 usage: FormatUsage(counts: d.object(forKey: Key.usage) as? [String: [String: Int]] ?? [:]),
                 hasCompletedOnboarding: d.bool(forKey: Key.onboarded),
                 profile: d.string(forKey: Key.profile).flatMap(StorageProfile.init) ?? installed ?? .photo,
                 device: d.string(forKey: Key.device).flatMap(DeviceMode.init) ?? .auto)
        s.launchAtLogin = flag(Key.login, false); s.openWindowOnManualLaunch = flag(Key.openWindow, true)
        s.showInDock = flag(Key.dock, false); s.closeWindowToTray = flag(Key.closeToTray, true)
        s.dragTriggerEnabled = flag(Key.dragOn, true); s.dragModifier = pick(Key.modifier, .option)
        s.flipKey = pick(Key.flip, .tab); s.scrollToFlipEnabled = flag(Key.scroll, true)
        s.dragButton = pick(Key.button, .left); s.holdToOpenEnabled = flag(Key.holdOn, false)
        s.holdToOpenMs = number(Key.holdMs, 450); s.dragDistance = number(Key.distance, 12)  // clamped by their didSet: a hand-edited value never breaks the gesture
        s.globalShortcutEnabled = flag(Key.shortcutOn, false); s.globalShortcut = Shortcut.parse(d.string(forKey: Key.shortcut)) ?? .default
        s.startSide = d.string(forKey: Key.startSide).flatMap(Side.init(key:)) ?? .a
        s.donutSize = pick(Key.size, .normal); s.glassClarity = pick(Key.clarity, .bening)
        s.accent = pick(Key.accent, .ungu); s.appearance = pick(Key.appearance, .sistem)
        s.videoResolution = pick(Key.videoRes, .asli)  // a missing or unknown spelling is "Asli": the upgrade never changes a video's size
        // The first v0.4.0 builds wrote "navy" for everybody, because navy was the default and `save` writes every key. That was never a choice, so it
        // moves to the new default; a navy picked after this migration is written together with the schema and stays.
        if (d.object(forKey: Key.schema) as? Int ?? 1) < Self.schema, s.accent == .navy { s.accent = .ungu }
        s.layout = d.data(forKey: Key.layout).flatMap { try? JSONDecoder().decode(DonutLayout.self, from: $0) } ?? DonutLayout()
        return s
    }

    public func save(_ d: UserDefaults = .standard) {
        d.set(edge.rawValue, forKey: Key.edge)
        d.set(video.rawValue, forKey: Key.video)
        d.set(outputFolder?.path ?? "", forKey: Key.folder)
        d.set(compress.rawValue, forKey: Key.compress)
        d.set(usage.counts, forKey: Key.usage)
        d.set(hasCompletedOnboarding, forKey: Key.onboarded)
        d.set(profile.rawValue, forKey: Key.profile)
        d.set(device.rawValue, forKey: Key.device)
        d.set(videoResolution.rawValue, forKey: Key.videoRes)
        d.set(launchAtLogin, forKey: Key.login); d.set(openWindowOnManualLaunch, forKey: Key.openWindow)
        d.set(showInDock, forKey: Key.dock); d.set(closeWindowToTray, forKey: Key.closeToTray)
        d.set(dragTriggerEnabled, forKey: Key.dragOn); d.set(dragModifier.rawValue, forKey: Key.modifier)
        d.set(dragButton.rawValue, forKey: Key.button); d.set(holdToOpenEnabled, forKey: Key.holdOn)
        d.set(holdToOpenMs, forKey: Key.holdMs); d.set(dragDistance, forKey: Key.distance)
        d.set(globalShortcutEnabled, forKey: Key.shortcutOn); d.set(globalShortcut.text, forKey: Key.shortcut)
        d.set(flipKey.rawValue, forKey: Key.flip); d.set(scrollToFlipEnabled, forKey: Key.scroll); d.set(startSide.key, forKey: Key.startSide)
        d.set(Self.schema, forKey: Key.schema)
        d.set(donutSize.rawValue, forKey: Key.size); d.set(glassClarity.rawValue, forKey: Key.clarity)
        d.set(accent.rawValue, forKey: Key.accent); d.set(appearance.rawValue, forKey: Key.appearance)
        if layout.isDefault { d.removeObject(forKey: Key.layout) } else if let data = try? JSONEncoder().encode(layout) { d.set(data, forKey: Key.layout) }
    }
}
