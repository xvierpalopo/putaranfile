import CoreGraphics
import Foundation
import Testing
@testable import DonutCore

/// How a launch, a second launch, a close and a disconnected monitor behave (the window itself is AppKit; the decisions are here).
@Suite struct LaunchLifecycleTests {
    private func plan(_ args: [String] = ["PutaranFile"], login: Bool = false, files: Bool = false, selfTest: Bool = false, _ s: AppSettings = AppSettings()) -> LaunchPlan {
        LaunchMode.plan(arguments: args, loginItem: login, filesAtLaunch: files, selfTest: selfTest, settings: s)
    }

    @Test func aBackgroundStartIsTheMenuBarIconAndNothingElse() {
        for p in [plan(["PutaranFile", "--background"]), plan(login: true), plan(["PutaranFile", "--background"], login: true)] {
            #expect(p == LaunchPlan(quiet: true, showsWindow: false, dockIcon: false), "0 windows, accessory (no Dock icon)")
        }
    }

    @Test func aBackgroundStartIgnoresTheOpenWindowSetting() {
        var s = AppSettings(); s.openWindowOnManualLaunch = true
        #expect(!plan(["PutaranFile", "--background"], s).showsWindow && !plan(login: true, s).showsWindow)
    }

    @Test func aManualStartShowsTheControlCenterAndTheDockIcon() {
        #expect(plan() == LaunchPlan(quiet: false, showsWindow: true, dockIcon: true))
        var off = AppSettings(); off.openWindowOnManualLaunch = false
        #expect(plan(["PutaranFile"], off) == LaunchPlan(quiet: false, showsWindow: false, dockIcon: false), "the user's own switch: menu bar only even when opened by hand")
    }

    @Test func filesAtLaunchAndTheSelfTestStayQuietToo() {
        #expect(plan(files: true) == LaunchPlan(quiet: true, showsWindow: false, dockIcon: false), "the Quick Action starts the app with files: no window pops up")
        #expect(!plan(selfTest: true).showsWindow)
    }

    @Test func showInDockKeepsTheIconEvenWithoutAWindow() {
        var s = AppSettings(); s.showInDock = true
        #expect(plan(["PutaranFile", "--background"], s) == LaunchPlan(quiet: true, showsWindow: false, dockIcon: true))
    }

    @Test func openingTheAppAgainAlwaysBringsTheWindowAndNeverAProcess() {
        #expect(LaunchMode.reopen(windowOpen: false, minimized: false) == .createAndShow, "closed to the menu bar: it comes back")
        #expect(LaunchMode.reopen(windowOpen: true, minimized: false) == .focus, "behind other apps: to the front with the keyboard")
        #expect(LaunchMode.reopen(windowOpen: true, minimized: true) == .deminiaturizeAndFocus)
    }

    @Test func closingHidesOrQuitsAsTheSwitchSays() {
        var s = AppSettings()
        #expect(s.closeWindowToTray && LaunchMode.close(s) == .hideToMenuBar)
        s.closeWindowToTray = false
        #expect(LaunchMode.close(s) == .quit)
    }

    @Test func theDockIconFollowsTheWindowOnlyWhenNothingElseAsks() {
        let s = AppSettings()
        #expect(LaunchMode.showsInDock(windowOpen: true, settings: s) && !LaunchMode.showsInDock(windowOpen: false, settings: s), "hidden to the menu bar: the icon leaves the Dock again")
    }
}

@Suite struct WindowPlacementTests {
    private let main = CGRect(x: 0, y: 25, width: 1440, height: 875)  // visible frame: menu bar and Dock excluded
    private let second = CGRect(x: 1440, y: 100, width: 1920, height: 1080)
    private func safe(_ saved: CGRect?, _ screens: [CGRect]? = nil) -> CGRect { WindowPlacement.safeFrame(saved: saved, screens: screens ?? [main]) }
    private func inside(_ r: CGRect, _ screens: [CGRect]) -> Bool { screens.contains { $0.insetBy(dx: -0.001, dy: -0.001).contains(r) } }

    @Test func firstRunIsCentredAtTheDefaultSize() {
        let r = safe(nil)
        #expect(r.size == WindowPlacement.defaultSize && r.midX == main.midX && r.midY == main.midY && inside(r, [main]))
    }

    @Test func aFrameThatFitsIsKeptExactly() {
        let saved = CGRect(x: 120, y: 80, width: 1000, height: 640)
        #expect(safe(saved) == saved)
        #expect(safe(CGRect(x: 1500, y: 150, width: 1100, height: 700), [main, second]) == CGRect(x: 1500, y: 150, width: 1100, height: 700), "on the second monitor, which is still there")
    }

    @Test func aWindowLeftOnAnUnpluggedMonitorComesBackOnTheMainScreen() {
        let r = safe(CGRect(x: 2000, y: 200, width: 1100, height: 700))  // the second screen is gone
        #expect(inside(r, [main]) && r.size == CGSize(width: 1100, height: 700) && r.midX == main.midX)
        #expect(inside(safe(CGRect(x: -3000, y: 100, width: 1020, height: 660)), [main]), "a monitor to the left that is gone too")
        #expect(inside(safe(CGRect(x: 100, y: 5000, width: 1020, height: 660)), [main]), "far above any screen")
    }

    @Test func aWindowHangingOverAnEdgeIsPulledBack() {
        let r = safe(CGRect(x: 900, y: 25, width: 1020, height: 660))  // 480 pt past the right edge
        #expect(inside(r, [main]) && r.maxX == main.maxX && r.size == CGSize(width: 1020, height: 660))
        let down = safe(CGRect(x: 100, y: -300, width: 1020, height: 660))  // under the Dock: the title bar is still there, the window is moved up
        #expect(inside(down, [main]) && down.minY == main.minY)
    }

    @Test func aWindowBiggerThanTheScreenIsShrunkToIt() {
        let r = safe(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        #expect(inside(r, [main]) && r.width == main.width && r.height == main.height)
        let small = safe(CGRect(x: 100, y: 100, width: 300, height: 200))
        #expect(small.width >= WindowPlacement.minSize.width && small.height >= WindowPlacement.minSize.height && inside(small, [main]), "never below the minimum the pages need")
    }

    @Test func aTitleBarOffEveryScreenCountsAsLost() {
        // the body overlaps the screen but the grip does not: it could never be dragged back
        let r = safe(CGRect(x: 100, y: -640, width: 1020, height: 660))
        #expect(inside(r, [main]) && r.midY == main.midY)
    }

    @Test func garbageNeverEscapes() {
        for bad in [CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100), CGRect(x: 0, y: 0, width: 0, height: 0), CGRect(x: 0, y: CGFloat.infinity, width: 100, height: 100)] {
            #expect(inside(safe(bad), [main]))
        }
        #expect(WindowPlacement.safeFrame(saved: nil, screens: []).size == WindowPlacement.defaultSize, "no screen at all: a size, never a crash")
    }

    @Test func theLargestOverlapPicksTheScreenWhenTwoTouchTheWindow() {
        let straddle = CGRect(x: 1200, y: 200, width: 1100, height: 700)  // 240 pt on the main screen, 860 on the second
        let r = safe(straddle, [main, second])
        #expect(inside(r, [second]) && r.size == straddle.size)
    }
}
