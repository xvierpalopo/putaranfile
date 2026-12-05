import AppKit
import DonutCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    let donut = DonutController()
    private let trigger = DragTrigger()
    private let hotkey = GlobalHotkey()
    private let popover = NSPopover()
    private let notifier = Notifier()
    private let controlCenter: ControlCenter
    private var status: StatusIcon?
    var onReady: (() -> Void)?
    private var launched = false
    private var early: [URL] = []  // files that arrived with the launch itself

    override init() {
        let jobs = JobCenter(store: .standard) { job, plan in try Sidecar.runner(for: job, plan: plan) }
        model = AppModel(jobs: jobs)
        controlCenter = ControlCenter(model: model)
        super.init()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        launched = true
        SetupRunner().syncIfStale()  // an updated app brings newer Python scripts: refresh the copy in Application Support
        let icon = StatusIcon(jobs: model.jobs)
        icon.item.button?.target = self; icon.item.button?.action = #selector(togglePopover)
        status = icon
        popover.behavior = .transient
        MainMenu.install(openSettings: #selector(showControlCenter), target: self)
        model.openControlCenter = { [unowned self] in popover.performClose(nil); showControlCenter() }
        model.onSettingsChange = { [unowned self] old, new in settingsChanged(from: old, to: new) }
        model.onShortcutRecording = { [unowned self] in syncHotkey() }
        model.testDonut = { [unowned self] in showTestDonut() }
        hotkey.onPress = { [unowned self] in openFromShortcut() }
        controlCenter.onChange = { [unowned self] in syncDock() }
        popover.contentViewController = NSHostingController(rootView: PopoverView(model: model, jobs: model.jobs))
        model.jobs.onStart = { [unowned self] in Trace.log("job start \($0.title) \($0.input.lastPathComponent)"); notifier.start($0) }
        model.jobs.onFinish = { [unowned self] in Trace.log("job end ok=\($1.ok) \($1.outputs.map { URL(fileURLWithPath: $0).lastPathComponent }) \($1.detail ?? "")"); notifier.finish($0, $1) }

        donut.onChoose = { [unowned self] slice, urls in model.choose(slice, urls) }
        trigger.settings = { [unowned self] in model.settings }
        trigger.isActive = { [unowned self] in donut.isVisible }
        trigger.onBegin = { [unowned self] p, urls, selection in armDonut(); donut.show(at: p, urls: urls, mode: selection ? .gesture : .drag) }
        trigger.onEnd = { [unowned self] in donut.hide() }
        trigger.onMove = { [unowned self] p in donut.hover(atScreen: p) }
        trigger.onRelease = { [unowned self] p in donut.activate(atScreen: p) }
        trigger.onFinderProblem = { [unowned self] f in model.finderNote = f.message; model.refreshFinderAccess() }
        trigger.onEscape = { [unowned self] in donut.hide() }
        trigger.onFlip = { [unowned self] in donut.flip() }
        trigger.onScroll = { [unowned self] dy in donut.scroll(dy) }
        trigger.installMouse()
        refreshTrust()
        // macOS posts this when the user flips the Accessibility switch: pick it up without polling
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self?.refreshTrust() } }
        }
        applyLook()
        Brand.applyDevelopmentIcon()
        syncHotkey()
        syncDock()  // "Tampilkan di Dock" also applies to a silent start
        model.syncLaunchAtLogin()
        // a silent start (Launch at Login, `--background`) is the menu bar icon and nothing else; so are the Quick Action's `open -g` start
        // with files and the self-test. Only a manual launch shows the Control Center.
        let plan = LaunchMode.plan(arguments: CommandLine.arguments, loginItem: Self.launchedAsLoginItem(), filesAtLaunch: !early.isEmpty,
                                   selfTest: CommandLine.arguments.contains("--selftest"), settings: model.settings)
        Trace.log("launch background=\(plan.quiet) controlCenter=\(plan.showsWindow)")
        if plan.showsWindow { showControlCenter() }
        SingleInstance.listen { [weak self] in MainActor.assumeIsolated { self?.showControlCenter() } }
        onReady?()
        openFiles(early); early = []
    }

    // MARK: the Control Center, the Dock icon and the look

    @objc private func showControlCenter() { controlCenter.show() }

    /// Opening the app again (Spotlight, Applications, Finder, the Dock icon) while it runs in the background brings the Control Center to the front:
    /// created if it was closed to the menu bar, un-minimized if it was minimized, focused if it was open behind other apps. Never a second process.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let action = LaunchMode.reopen(windowOpen: controlCenter.isOpen, minimized: controlCenter.isMiniaturized)
        Trace.log("reopen \(action)")
        showControlCenter()
        return false
    }

    /// The Dock icon follows the window (or the user's choice). Menu bar only otherwise: no icon, never steals focus from Finder.
    private func syncDock() {
        let want: NSApplication.ActivationPolicy = LaunchMode.showsInDock(windowOpen: controlCenter.isOpen, settings: model.settings) ? .regular : .accessory
        if NSApp.activationPolicy() != want { NSApp.setActivationPolicy(want) }
    }

    private func applyLook() { NSApp.appearance = model.settings.appearance.nsAppearance }

    private func settingsChanged(from old: AppSettings, to new: AppSettings) {
        if old.appearance != new.appearance { applyLook() }
        if old.showInDock != new.showInDock { syncDock() }
        if old.globalShortcutEnabled != new.globalShortcutEnabled || old.globalShortcut != new.globalShortcut { syncHotkey() }
        if old.dragButton != new.dragButton, new.dragButton != .left { model.refreshFinderAccess() }  // those gestures read Finder's selection
    }

    // MARK: the global shortcut and the interactive Donut

    /// Registers the shortcut when it is on (and not being re-recorded), releases it otherwise. A refusal or a likely collision is said in words.
    private func syncHotkey() {
        let s = model.settings
        guard s.globalShortcutEnabled, !model.shortcutRecording else { hotkey.unregister(); if !model.shortcutRecording { model.shortcutNote = nil }; return }
        if let f = hotkey.register(s.globalShortcut) {
            model.shortcutNote = GlobalHotkey.explain(f, s.globalShortcut)
        } else {
            model.shortcutNote = SystemShortcuts.conflict(for: s.globalShortcut) ?? s.globalShortcut.knownConflict
            model.refreshFinderAccess()
        }
        Trace.log("hotkey \(s.globalShortcut.text) registered=\(hotkey.registered != nil) note=\(model.shortcutNote ?? "-")")
    }

    /// The shortcut: what Finder has selected, as a Donut at the pointer. Pressing it again closes it.
    private func openFromShortcut() {
        if donut.isVisible { donut.hide(); return }
        guard FinderSelection.isFrontmost else { model.finderNote = FinderSelection.Failure.notFinder.message; NSSound.beep(); return }
        Task { @MainActor in
            switch await FinderSelection.read() {
            case .success(let urls):
                model.finderNote = nil
                armDonut()
                if !donut.show(at: NSEvent.mouseLocation, urls: urls, mode: .pick) { model.finderNote = "Belum ada aksi untuk jenis file ini."; NSSound.beep() }
            case .failure(let f):
                model.finderNote = f.message; NSSound.beep(); model.refreshFinderAccess()
            }
        }
    }

    /// "Uji Donut": a sample photo's Donut at the pointer, to try hover, flip and the look without dragging anything. Choosing only shows what would run.
    private func showTestDonut() {
        if donut.isVisible { donut.hide(); return }
        armDonut()
        donut.show(at: NSEvent.mouseLocation, urls: DonutCategory.foto.sampleFiles, mode: .test)
    }

    /// What the next Donut needs from Pengaturan: its look and gestures, and which Remove BG Slices the engine pack and the disk allow.
    private func armDonut() { donut.settings = model.settings; donut.access = model.access }

    /// Started by the login item? macOS cannot pass arguments to `SMAppService.mainApp`, but the launch Apple Event says so.
    private static func launchedAsLoginItem() -> Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication) else { return false }
        return e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    // MARK: entry points from outside: the URL scheme and the Finder Quick Action

    /// Plain files (what the Quick Action workflow sends with `open -b`, and "Open With"), or `putaranfile://removebg?f=<path>&f=<path>`.
    func application(_ app: NSApplication, open urls: [URL]) {
        Trace.log("open \(urls.count) url(s) launched=\(launched)")
        // cold start: LaunchServices delivers the files BEFORE applicationDidFinishLaunching, when the notification and menu bar
        // hooks are not wired yet. A job started now would run without its "started" notification, so wait for the launch.
        if launched { openFiles(urls) } else { early += urls }
    }

    private func openFiles(_ urls: [URL]) {
        var files: [URL] = []
        for u in urls {
            if u.isFileURL { files.append(u); continue }
            guard u.scheme == "putaranfile", u.host == "removebg" else { continue }
            files += (URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []).filter { $0.name == "f" }.compactMap(\.value).map { URL(fileURLWithPath: $0) }
        }
        removeBG(files)
    }

    /// Boundary: only real, regular files (a URL can come from any web page), at most 200 at a time.
    private func removeBG(_ files: [URL]) {
        let ok = files.filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.path, isDirectory: &d) && !d.boolValue }.prefix(200)
        guard !ok.isEmpty else { return }
        // the Quick Action is silent: when the pack does not cover the file, the window that says why comes up instead of nothing happening
        if !model.add(Array(ok)) { showControlCenter() }
    }

    func applicationWillTerminate(_ n: Notification) {
        trigger.remove()
        hotkey.unregister()
        model.jobs.cancelAll()
        ProcessRunner.terminateAll()  // nothing may outlive the app
    }

    /// Selftest only: real mouse/scroll input must not drive the Donut while it is being measured.
    func detachGlobalMonitors() { trigger.remove() }

    private func refreshTrust() {
        model.trusted = AXIsProcessTrusted()
        Trace.log("accessibility trusted=\(model.trusted)")
        if model.trusted { trigger.installKeys() }
    }

    @objc private func togglePopover() {
        guard let b = status?.item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        refreshTrust()
        model.engine.refresh()
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
}
