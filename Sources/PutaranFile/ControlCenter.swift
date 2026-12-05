import AppKit
import DonutCore
import SwiftUI

/// The Control Center window. Closing it only hides it (the menu bar app and drag-to-Donut keep running) unless the user chose to quit instead.
/// The Dock icon exists while the window is open (or always, if the user wants it): `onChange` tells the AppDelegate to re-evaluate.
@MainActor
final class ControlCenter: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    private(set) var isOpen = false
    var onChange: () -> Void = {}

    init(model: AppModel) { self.model = model }

    var isMiniaturized: Bool { window?.isMiniaturized ?? false }

    /// Brings the window up, whatever state it was in (never created, hidden in the menu bar, minimized, open behind other apps): in front, key, app active.
    /// A window that comes back from the menu bar opens on Beranda; one that was already open keeps the page it is on.
    func show() {
        let coming = !isOpen
        let w = window ?? makeWindow()
        window = w
        if coming { model.resetControlCenterTab() }
        isOpen = true
        onChange()  // the Dock icon first, so the window comes up as a normal, focusable app window
        if w.isMiniaturized { w.deminiaturize(nil) }
        keepOnScreen(w)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The frame AppKit restored may belong to a monitor that is gone, or be larger than this screen: it is moved or shrunk, never shown out of reach.
    private func keepOnScreen(_ w: NSWindow) {
        let safe = WindowPlacement.safeFrame(saved: w.frame, screens: NSScreen.screens.map(\.visibleFrame))
        if safe != w.frame { w.setFrame(safe, display: true) }
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "PutaranFile"
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.contentMinSize = WindowPlacement.minSize
        let host = NSHostingController(rootView: ControlCenterView(model: model, jobs: model.jobs))
        host.sizingOptions = []  // the window keeps the size the user gave it, whatever the page needs
        w.contentViewController = host
        w.setContentSize(WindowPlacement.defaultSize)
        w.center()
        w.setFrameAutosaveName("PutaranFile.ControlCenter")  // size and place are remembered; `keepOnScreen` vets them every time the window is shown
        w.delegate = self
        return w
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch LaunchMode.close(model.settings) {
        case .hideToMenuBar:  // the Donut keeps working, the Dock icon goes, nothing else runs
            sender.orderOut(nil)
            isOpen = false
            onChange()
        case .quit:
            NSApp.terminate(nil)  // `applicationWillTerminate` stops every child process
        }
        return false
    }

}

/// A menu bar app has no main menu; once the Dock icon is there, Cmd+Q, Cmd+W and copy/paste in the window's fields must work.
@MainActor
enum MainMenu {
    static func install(openSettings: Selector, target: AnyObject) {
        let main = NSMenu()
        func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "", mods: NSEvent.ModifierFlags = .command, target t: AnyObject? = nil) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods; i.target = t
        }
        func submenu(_ title: String, _ fill: (NSMenu) -> Void) {
            let item = NSMenuItem(); let m = NSMenu(title: title); fill(m); item.submenu = m; main.addItem(item)
        }
        submenu("PutaranFile") { m in
            add(m, "Tentang PutaranFile", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            m.addItem(.separator())
            add(m, "Pengaturan…", openSettings, ",", target: target)
            m.addItem(.separator())
            add(m, "Sembunyikan PutaranFile", #selector(NSApplication.hide(_:)), "h")
            m.addItem(.separator())
            add(m, "Keluar dari PutaranFile", #selector(NSApplication.terminate(_:)), "q")
        }
        submenu("Edit") { m in
            add(m, "Urungkan", Selector(("undo:")), "z"); add(m, "Ulangi", Selector(("redo:")), "Z")
            m.addItem(.separator())
            add(m, "Potong", #selector(NSText.cut(_:)), "x"); add(m, "Salin", #selector(NSText.copy(_:)), "c")
            add(m, "Tempel", #selector(NSText.paste(_:)), "v"); add(m, "Pilih Semua", #selector(NSText.selectAll(_:)), "a")
        }
        submenu("Jendela") { m in
            add(m, "Tutup", #selector(NSWindow.performClose(_:)), "w"); add(m, "Minimalkan", #selector(NSWindow.performMiniaturize(_:)), "m")
        }
        NSApp.mainMenu = main
    }
}
