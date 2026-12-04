import AppKit
import DonutCore

/// Option + dragging files anywhere => Donut. Global monitors are passive: they only fire on events, so waiting costs nothing.
/// Mouse events need no permission; Tab/Esc (key events) need Accessibility, so those monitors are added only once trusted.
@MainActor
final class DragTrigger {
    var isActive: () -> Bool = { false }
    var settings: () -> AppSettings = { AppSettings() }  // read at every event: a change in the Control Center applies to the next drag
    var onBegin: (NSPoint, [URL]) -> Void = { _, _ in }
    var onEnd: () -> Void = {}
    var onFlip: () -> Void = {}
    var onEscape: () -> Void = {}
    var onScroll: (Double) -> Void = { _ in }

    private var mouse: Any?
    private var keys: Any?
    private var localKeys: Any?
    private var pasteboardAtMouseDown = NSPasteboard(name: .drag).changeCount

    var keysInstalled: Bool { keys != nil }

    func installMouse() {
        guard mouse == nil else { return }
        // While a drag is over the Donut the keyboard can belong to this app (a local event): the global monitor below then
        // never fires. A local monitor needs no permission, so Tab and Esc work in that case even without Accessibility.
        localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                Trace.log("key(local) code=\(e.keyCode) active=\(self?.isActive() ?? false)")
                guard let self, self.isActive() else { return }
                self.dispatch(e.keyCode)
            }
            return e
        }
        mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }
    }

    func installKeys() {
        guard keys == nil, AXIsProcessTrusted() else { return }
        keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                Trace.log("key code=\(e.keyCode) active=\(self?.isActive() ?? false)")
                guard let self, self.isActive() else { return }
                self.dispatch(e.keyCode)
            }
        }
    }

    /// Esc cancels; the flip key (Tab by default, or none) turns the Donut. Every other key, Tab included when it is not the flip key, is left alone.
    private func dispatch(_ code: UInt16) {
        switch settings().keyAction(code: code) {
        case .flip: onFlip()
        case .cancel: onEscape()
        case nil: break
        }
    }

    func remove() {
        [mouse, keys, localKeys].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        mouse = nil; keys = nil; localKeys = nil
    }

    static func keys(_ f: NSEvent.ModifierFlags) -> ModifierKeys {
        var k: ModifierKeys = []
        if f.contains(.option) { k.insert(.option) }
        if f.contains(.control) { k.insert(.control) }
        if f.contains(.shift) { k.insert(.shift) }
        if f.contains(.command) { k.insert(.command) }
        return k
    }

    private func handle(_ e: NSEvent) {
        let pb = NSPasteboard(name: .drag)
        switch e.type {
        case .leftMouseDown: pasteboardAtMouseDown = pb.changeCount
        case .leftMouseDragged:
            // the drag pasteboard keeps the LAST drag's files, so only a changed pasteboard means a file drag has begun
            guard settings().triggers(with: Self.keys(e.modifierFlags)), !isActive(), pb.changeCount != pasteboardAtMouseDown else { return }
            pasteboardAtMouseDown = pb.changeCount
            let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            if !urls.isEmpty { onBegin(NSEvent.mouseLocation, urls) }
        case .leftMouseUp: if isActive() { onEnd() }
        case .scrollWheel: Trace.log("scroll(global) dy=\(e.scrollingDeltaY) active=\(isActive())"); if isActive(), settings().wheelFlips { onScroll(Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 4)) }  // pointer outside the Donut
        default: break
        }
    }
}
