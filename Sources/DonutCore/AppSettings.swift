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

    // startup and window
    public var launchAtLogin = false
    public var openWindowOnManualLaunch = true  // a background launch never opens it, whatever this says
    public var showInDock = false  // the Dock icon is also shown while the Control Center is open
    public var closeWindowToTray = true  // closing the window keeps the menu bar app (and drag-to-Donut) running

    // gestures
    public var dragTriggerEnabled = true
    public var dragModifier = DragModifier.option
    public var flipKey = FlipKey.tab
    public var scrollToFlipEnabled = true

    // look
    public var donutSize = DonutSize.normal
    public var glassClarity = GlassClarity.bening
    public var accent = AccentChoice.navy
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
        static let size = "donutSize", clarity = "glassClarity", accent = "accentColor", appearance = "appearance", layout = "donutLayout" }

    /// `installed`: what is already on disk, so a Mac that was set up before profiles existed starts on its real profile.
    public static func load(_ d: UserDefaults = .standard, installed: StorageProfile? = nil) -> AppSettings {
        func flag(_ k: String, _ fallback: Bool) -> Bool { d.object(forKey: k) as? Bool ?? fallback }  // `bool(forKey:)` would turn "missing" into false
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
        s.donutSize = pick(Key.size, .normal); s.glassClarity = pick(Key.clarity, .bening)
        s.accent = pick(Key.accent, .navy); s.appearance = pick(Key.appearance, .sistem)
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
        d.set(launchAtLogin, forKey: Key.login); d.set(openWindowOnManualLaunch, forKey: Key.openWindow)
        d.set(showInDock, forKey: Key.dock); d.set(closeWindowToTray, forKey: Key.closeToTray)
        d.set(dragTriggerEnabled, forKey: Key.dragOn); d.set(dragModifier.rawValue, forKey: Key.modifier)
        d.set(flipKey.rawValue, forKey: Key.flip); d.set(scrollToFlipEnabled, forKey: Key.scroll)
        d.set(donutSize.rawValue, forKey: Key.size); d.set(glassClarity.rawValue, forKey: Key.clarity)
        d.set(accent.rawValue, forKey: Key.accent); d.set(appearance.rawValue, forKey: Key.appearance)
        if layout.isDefault { d.removeObject(forKey: Key.layout) } else if let data = try? JSONEncoder().encode(layout) { d.set(data, forKey: Key.layout) }
    }
}
