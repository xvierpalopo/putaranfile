import AppKit
import DonutCore

/// Dragging files anywhere => Donut, the way Pengaturan says: the modifier, the mouse button, the drag distance and Hold-to-Open all live in `DonutCore.DragSession`
/// (pure, unit-tested); this class only feeds it events. Global monitors are passive: they only fire on events, so waiting costs nothing, and the hold timer
/// exists only while one drag waits for it. Mouse events need no permission; Tab/Esc (key events) need Accessibility, so those monitors are added only once trusted.
@MainActor
final class DragTrigger {
    var isActive: () -> Bool = { false }
    var settings: () -> AppSettings = { AppSettings() }  // read at every event: a change in the Control Center applies to the next drag
    /// Where the pointer is and what is being dragged. `fromSelection`: the files are what Finder had selected (middle/right button), not a drag.
    var onBegin: (NSPoint, [URL], _ fromSelection: Bool) -> Void = { _, _, _ in }
    var onEnd: () -> Void = {}  // the left button went up after the Donut opened: the drop (if any) lands separately
    var onMove: (NSPoint) -> Void = { _ in }  // pointer, while a middle/right gesture holds the Donut open
    var onRelease: (NSPoint) -> Void = { _ in }  // that button went up: choose the slice under the pointer, or close
    var onFinderProblem: (FinderSelection.Failure) -> Void = { _ in }
    var onFlip: () -> Void = {}
    var onEscape: () -> Void = {}
    var onScroll: (Double) -> Void = { _ in }

    private var mouse: Any?
    private var keys: Any?
    private var localKeys: Any?
    private var session: DragSession?
    private var downType = NSEvent.EventType.leftMouseDown
    private var pasteboardAtDown = NSPasteboard(name: .drag).changeCount
    private var pressedInFinder = false
    private var fromSelection = false  // the open Donut belongs to a middle/right gesture
    private var hold: Timer?
    private var generation = 0  // a Finder answer that arrives after the button went up is ignored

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
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged, .rightMouseUp,
                                           .otherMouseDown, .otherMouseDragged, .otherMouseUp, .scrollWheel]
        mouse = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in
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
        endSession()
    }

    static func keys(_ f: NSEvent.ModifierFlags) -> ModifierKeys {
        var k: ModifierKeys = []
        if f.contains(.option) { k.insert(.option) }
        if f.contains(.control) { k.insert(.control) }
        if f.contains(.shift) { k.insert(.shift) }
        if f.contains(.command) { k.insert(.command) }
        return k
    }

    // MARK: events

    private static func types(for b: DragButton) -> (down: NSEvent.EventType, dragged: NSEvent.EventType, up: NSEvent.EventType) {
        switch b {
        case .left: (.leftMouseDown, .leftMouseDragged, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseDragged, .rightMouseUp)
        case .middle: (.otherMouseDown, .otherMouseDragged, .otherMouseUp)
        }
    }

    private func isTriggerButton(_ e: NSEvent, _ b: DragButton) -> Bool { b != .middle || e.buttonNumber == 2 }  // other buttons (3, 4) are not the wheel

    private func handle(_ e: NSEvent) {
        if e.type == .scrollWheel {
            Trace.log("scroll(global) dy=\(e.scrollingDeltaY) active=\(isActive())")
            if isActive(), settings().wheelFlips { onScroll(Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 4)) }  // pointer outside the Donut
            return
        }
        let s = settings(), t = Self.types(for: s.dragButton)
        guard e.type == t.down || e.type == t.dragged || e.type == t.up, isTriggerButton(e, s.dragButton) else { return }  // every other button costs one comparison

        switch e.type {
        case t.down:
            endSession()
            guard s.dragTriggerEnabled, !isActive() else { return }
            let p = NSEvent.mouseLocation
            session = DragSession(x: p.x, y: p.y)
            downType = e.type
            if s.dragButton == .left { pasteboardAtDown = NSPasteboard(name: .drag).changeCount } else { pressedInFinder = FinderSelection.isFrontmost }
        case t.dragged:
            guard var ses = session else { return }
            let p = NSEvent.mouseLocation
            if ses.opened { session = ses; if fromSelection { onMove(p) }; return }
            let out = ses.move(x: p.x, y: p.y, at: e.timestamp, held: Self.keys(e.modifierFlags), settings: s, isFileDrag: { [self] in isFileDrag(s) })
            session = ses
            if out == .open { open(at: p, s) } else { armHold(s) }
        case t.up:
            let was = session?.opened ?? false, selection = fromSelection
            endSession()
            guard was else { return }
            if selection { onRelease(NSEvent.mouseLocation) } else if isActive() { onEnd() }
        default: break
        }
    }

    /// Left button: the drag pasteboard changed since the press and holds files (it keeps the LAST drag's files, so only a change means a drag has begun).
    /// Middle/right: nothing is dragged, so the press must have happened in Finder.
    private func isFileDrag(_ s: AppSettings) -> Bool {
        guard s.dragButton == .left else { return pressedInFinder }
        let pb = NSPasteboard(name: .drag)
        return pb.changeCount != pasteboardAtDown && pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    private func open(at p: NSPoint, _ s: AppSettings) {
        hold?.invalidate(); hold = nil
        if s.dragButton == .left {
            let pb = NSPasteboard(name: .drag)
            pasteboardAtDown = pb.changeCount
            let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            fromSelection = false
            if !urls.isEmpty { onBegin(p, urls, false) }
            return
        }
        generation += 1
        let g = generation
        Task { @MainActor in
            let r = await FinderSelection.read()
            guard g == generation, session?.opened == true else { return }  // the button was released while Finder answered
            switch r {
            case .success(let urls): fromSelection = true; onBegin(NSEvent.mouseLocation, urls, true)
            case .failure(let f): onFinderProblem(f); endSession()
            }
        }
    }

    // MARK: Hold-to-Open

    /// One one-shot timer for the pause: set when the drag has started and nothing opened it; every wobble beyond the tolerance only moves the deadline.
    private func armHold(_ s: AppSettings) {
        guard hold == nil, let ses = session, let deadline = ses.holdDeadline(settings: s) else { return }
        let wait = max(deadline - ProcessInfo.processInfo.systemUptime, 0.005)
        hold = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.holdFired() } }
    }

    private func holdFired() {
        hold = nil
        let s = settings(), p = NSEvent.mouseLocation
        guard var ses = session, NSEvent.pressedMouseButtons != 0 else { endSession(); return }  // a missed mouse-up: do not open for a button that is not down
        let out = ses.tick(x: p.x, y: p.y, at: ProcessInfo.processInfo.systemUptime, settings: s)
        session = ses
        if out == .open { open(at: p, s) } else { armHold(s) }
    }

    private func endSession() {
        hold?.invalidate(); hold = nil
        session = nil; fromSelection = false; generation += 1
    }
}
