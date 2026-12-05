import CoreGraphics
import Foundation

// v0.4.0: the whole life of the window, as decisions without AppKit: how a launch looks, what clicking the app again does, what closing does,
// where the window may sit. AppDelegate and ControlCenter only carry these out, so they are unit-tested and ported 1:1 (docs/WINDOWS-SYNC.md §2.1).

/// What a launch looks like.
public struct LaunchPlan: Equatable, Sendable {
    /// No window, only the menu bar icon: a login item, `--background`, a Quick Action start with files, or the self-test.
    public var quiet: Bool
    public var showsWindow: Bool
    /// `.regular` (Dock icon, Cmd-Tab) rather than `.accessory` (menu bar only, never takes focus from Finder).
    public var dockIcon: Bool
}

/// What opening the app again does while it is running (Spotlight, Applications, Finder, the Dock icon): never a second process, always the window.
public enum ReopenAction: Equatable, Sendable {
    case createAndShow  // the window was closed to the menu bar: it comes back on Beranda
    case deminiaturizeAndFocus
    case focus  // already open (maybe behind other apps): bring it to the front and give it the keyboard
}

public enum CloseAction: Equatable, Sendable {
    case hideToMenuBar  // the process, the Donut and the menu bar icon keep running; the Dock icon goes
    case quit  // a clean exit: every child process is stopped
}

extension LaunchMode {
    public static func plan(arguments: [String], loginItem: Bool, filesAtLaunch: Bool, selfTest: Bool = false, settings: AppSettings) -> LaunchPlan {
        let quiet = isBackground(arguments: arguments, loginItem: loginItem) || filesAtLaunch || selfTest
        let window = opensControlCenter(background: quiet, settings: settings)
        return LaunchPlan(quiet: quiet, showsWindow: window, dockIcon: showsInDock(windowOpen: window, settings: settings))
    }

    public static func reopen(windowOpen: Bool, minimized: Bool) -> ReopenAction {
        !windowOpen ? .createAndShow : minimized ? .deminiaturizeAndFocus : .focus
    }

    public static func close(_ settings: AppSettings) -> CloseAction { closeKeepsRunning(settings) ? .hideToMenuBar : .quit }
}

/// Where the Control Center may be. The saved frame can belong to a monitor that is no longer connected, or to a larger screen than this one.
public enum WindowPlacement {
    public static let defaultSize = CGSize(width: 1020, height: 660)
    public static let minSize = CGSize(width: 940, height: 600)
    /// How much of the title bar must stay on a screen for the window to be grabbed and moved.
    static let grip = CGSize(width: 120, height: 28)

    /// `saved`: the frame the user left it in (nil = first run). `screens`: the visible frames (without menu bar and Dock) of every screen, the main one first.
    /// Size is kept (clamped to the screen and to `minSize`); position is kept when the title bar is still reachable, else the window is centred on the main screen;
    /// either way the result lies completely inside one screen.
    public static func safeFrame(saved: CGRect?, screens: [CGRect], size defaultSize: CGSize = defaultSize, minSize: CGSize = minSize) -> CGRect {
        guard let main = screens.first(where: { !$0.isEmpty }) else { return CGRect(origin: .zero, size: defaultSize) }
        func centred(_ s: CGSize) -> CGRect {
            let w = min(max(s.width, min(minSize.width, main.width)), main.width), h = min(max(s.height, min(minSize.height, main.height)), main.height)
            return CGRect(x: main.midX - w / 2, y: main.midY - h / 2, width: w, height: h)
        }
        guard let r = saved, r.width.isFinite, r.height.isFinite, r.origin.x.isFinite, r.origin.y.isFinite, r.width > 0, r.height > 0 else { return centred(defaultSize) }
        let title = CGRect(x: r.minX, y: r.maxY - grip.height, width: r.width, height: grip.height)  // y up: the top strip
        let hosts = screens.filter { !$0.isEmpty }
        func reachable(_ s: CGRect) -> Bool { let i = title.intersection(s); return !i.isNull && i.width >= min(grip.width, r.width) && i.height >= grip.height * 0.75 }
        guard let screen = hosts.filter(reachable).max(by: { area($0.intersection(r)) < area($1.intersection(r)) }) else { return centred(r.size) }
        let w = min(max(r.width, min(minSize.width, screen.width)), screen.width), h = min(max(r.height, min(minSize.height, screen.height)), screen.height)
        return CGRect(x: min(max(r.minX, screen.minX), screen.maxX - w), y: min(max(r.minY, screen.minY), screen.maxY - h), width: w, height: h)
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
}
