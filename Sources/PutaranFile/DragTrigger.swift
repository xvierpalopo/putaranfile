import AppKit

/// Option + dragging files anywhere => Donut. Global monitors are passive: they only fire on events, so waiting costs nothing.
/// Mouse events need no permission; Tab/Esc (key events) need Accessibility, so those monitors are added only once trusted.
@MainActor
final class DragTrigger {
    var isActive: () -> Bool = { false }
    var onBegin: (NSPoint, [URL]) -> Void = { _, _ in }
    var onEnd: () -> Void = {}
    var onTab: () -> Void = {}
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
                if e.keyCode == 48 { self.onTab(); return } else if e.keyCode == 53 { self.onEscape(); return }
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
                if e.keyCode == 48 { self.onTab() } else if e.keyCode == 53 { self.onEscape() }
            }
        }
    }

    func remove() {
        [mouse, keys, localKeys].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        mouse = nil; keys = nil; localKeys = nil
    }

    private func handle(_ e: NSEvent) {
        let pb = NSPasteboard(name: .drag)
        switch e.type {
        case .leftMouseDown: pasteboardAtMouseDown = pb.changeCount
        case .leftMouseDragged:
            // the drag pasteboard keeps the LAST drag's files, so only a changed pasteboard means a file drag has begun
            guard e.modifierFlags.contains(.option), !isActive(), pb.changeCount != pasteboardAtMouseDown else { return }
            pasteboardAtMouseDown = pb.changeCount
            let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            if !urls.isEmpty { onBegin(NSEvent.mouseLocation, urls) }
        case .leftMouseUp: if isActive() { onEnd() }
        case .scrollWheel: Trace.log("scroll(global) dy=\(e.scrollingDeltaY) active=\(isActive())"); if isActive() { onScroll(Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 4)) }  // pointer outside the Donut
        default: break
        }
    }
}
