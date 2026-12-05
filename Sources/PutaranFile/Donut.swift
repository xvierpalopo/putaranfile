import AppKit
import DonutCore
import MetalKit
import SwiftUI

// MARK: SwiftUI labels (the glass itself is the blur + the Metal shader underneath)

@MainActor
final class DonutModel: ObservableObject {
    @Published var slicesA: [Slice] = []
    @Published var slicesB: [Slice] = []
    @Published var flip = 0.0
    @Published var hover: Int?
    @Published var side = Side.a
    @Published var summary = ""
    @Published var confirm: String?  // after a drop: what was started (the Donut lingers a moment so you can see it)
    @Published var ways = "Tab atau scroll"  // how the user flips, from Pengaturan (the caption names it)
    @Published var strongHalo = false  // "Seimbang": heavier halo behind the labels
}

/// A soft dark halo straight on the glyphs: readable on a white wallpaper without thickening the glass.
private extension View {
    func halo(strong: Bool = false) -> some View {
        shadow(color: .black.opacity(strong ? 0.95 : 0.8), radius: 1.2, y: 0).shadow(color: .black.opacity(strong ? 0.7 : 0.5), radius: 3, y: 0.5).shadow(color: .black.opacity(strong ? 0.5 : 0.3), radius: 8, y: 1)
    }
}

struct DonutContent: View {
    @ObservedObject var m: DonutModel
    private let c = DonutGeometry.size / 2

    func face(_ slices: [Slice], active: Bool) -> some View {
        let r = DonutGeometry.radii(count: slices.count), rMid = (r.inner + r.outer) / 2
        return ZStack {
            ForEach(Array(slices.enumerated()), id: \.element.id) { i, s in
                let a = 2 * Double.pi * Double(i) / Double(slices.count)
                VStack(spacing: 2) {
                    Image(systemName: s.symbol).font(.system(size: 16, weight: .medium))
                    Text(s.title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(.white.opacity(s.enabled ? 1 : 0.55))
                .halo(strong: m.strongHalo)
                .scaleEffect(active && m.hover == i ? 1.08 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: m.hover)
                .position(x: c + rMid * sin(a), y: c - rMid * cos(a))
            }
        }
    }

    private var currentOuter: Double { DonutGeometry.radii(count: (m.flip < 0.5 ? m.slicesA : m.slicesB).count).outer }

    /// Under the ring, never in the hole: the Finder's drag badge sits at the pointer, which starts in the middle.
    private var caption: (String, String) {
        if let c = m.confirm { return (c, "") }
        if let h = m.hover {
            let s = (m.side == .a ? m.slicesA : m.slicesB)
            if s.indices.contains(h) { return (s[h].title, s[h].detail ?? "Lepaskan di sini") }
        }
        if m.slicesB.isEmpty { return (m.summary, "") }  // nothing on the other face: no flip to advertise
        return (m.summary, m.side == .a ? "Sisi A · \(m.ways): sisi B" : "Sisi B · \(m.ways): sisi A")
    }

    var body: some View {
        ZStack {
            ZStack {
                face(m.slicesA, active: m.side == .a).opacity(m.flip < 0.5 ? 1 : 0)
                face(m.slicesB, active: m.side == .b).opacity(m.flip < 0.5 ? 0 : 1)
                    .rotation3DEffect(.degrees(180), axis: (0, 1, 0))  // the back face reads un-mirrored
            }
            .rotation3DEffect(.degrees(180 * m.flip), axis: (0, 1, 0), perspective: 0.45)

            VStack(spacing: 1) {
                Text(caption.0).font(.system(size: 12, weight: .semibold))
                if !caption.1.isEmpty { Text(caption.1).font(.system(size: 10)).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .halo(strong: m.strongHalo)
            .fixedSize()
            .position(x: c, y: c + currentOuter + 18)
        }
        .frame(width: DonutGeometry.size, height: DonutGeometry.size)
    }
}

// MARK: AppKit shell

/// Blur mask = the Slice outlines themselves (same distance field as the shader), so the hole in the middle stays clear
/// and the frost never pokes out past the rim. 2x resolution, cached per (count): there are at most 6.
@MainActor
private var maskCache: [Int: NSImage] = [:]

@MainActor
private func sliceMask(count: Int) -> NSImage {
    if let m = maskCache[count] { return m }
    let size = DonutGeometry.size, scale = 2, px = Int(size) * scale
    let r = DonutGeometry.radii(count: count)
    var bytes = [UInt8](repeating: 0, count: px * px * 4)  // premultiplied black: only the alpha byte is ever non-zero
    for row in 0..<px {
        let y = size / 2 - (Double(row) + 0.5) / Double(scale)
        for col in 0..<px {
            let d = SliceShape.distance(x: (Double(col) + 0.5) / Double(scale) - size / 2, y: y, count: count, inner: r.inner, outer: r.outer)
            bytes[(row * px + col) * 4 + 3] = UInt8(max(0, min(1, 0.5 - d)) * 255)
        }
    }
    let img = CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: px * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    let out = NSImage(cgImage: img, size: NSSize(width: size, height: size))
    maskCache[count] = out
    return out
}

final class DonutPanel: NSPanel {
    init(content: NSView) {
        super.init(contentRect: NSRect(origin: .zero, size: content.frame.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        level = .popUpMenu; isMovable = false; hidesOnDeactivate = false; isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = content
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Backdrop blur (ring) + Metal rim + SwiftUI labels, and the drop target for the whole Donut.
final class DonutRootView: NSView {
    /// Bening: one frost layer as clear as AppKit allows. Seimbang: the darker HUD material, so labels read on a busy or light wallpaper.
    private(set) var frost = 0.65  // 0 = no blur at all, 1 = full material
    /// The Donut's size setting: the ring is drawn at its normal size and scaled as a whole (see `DonutController.layout`).
    var scale = 1.0
    let blur = NSVisualEffectView()
    let metal = MTKView()
    let labels: NSView
    var onMove: (NSPoint?) -> Bool = { _ in false }  // returns whether a droppable slice is under the pointer
    var onDrop: (NSPoint, [URL]) -> Bool = { _, _ in false }
    var onEnd: () -> Void = {}
    var onScroll: (Double) -> Void = { _ in }
    /// Only set while the Donut is open without a drag (shortcut, "Uji Donut"): the pointer moves over it and a click picks a slice.
    var onHover: ((NSPoint) -> Void)?
    var onClick: ((NSPoint) -> Void)?

    init(model: DonutModel) {
        labels = NSHostingView(rootView: DonutContent(m: model))
        let s = DonutGeometry.size
        super.init(frame: NSRect(x: 0, y: 0, width: s, height: s))
        wantsLayer = true
        // one frost layer, as clear as AppKit allows: backdrop shows through, lines and text behind stay readable
        blur.material = .underWindowBackground; blur.blendingMode = .behindWindow; blur.state = .active
        blur.alphaValue = frost  // appearance follows the system (or the Tampilan setting): a light frost in light mode, a dark one in dark mode
        for v in [blur, metal, labels] { v.frame = bounds; v.autoresizingMask = [.width, .height]; addSubview(v) }
        registerForDraggedTypes([.fileURL])
        // always-active: the panel never becomes key (the app stays in the background), but the pointer over it must still hover and click
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseMoved(with e: NSEvent) { onHover?(NSEvent.mouseLocation) }
    override func mouseDown(with e: NSEvent) { if let onClick { onClick(NSEvent.mouseLocation) } else { super.mouseDown(with: e) } }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    func setClarity(_ c: GlassClarity) {
        blur.material = c == .bening ? .underWindowBackground : .hudWindow
        frost = c == .bening ? 0.65 : 0.85
    }

    /// Pointer in the 320-point space the slices are laid out in: undo the size scale around the centre.
    private func local(_ d: NSDraggingInfo) -> NSPoint { Self.unscale(convert(d.draggingLocation, from: nil), centre: bounds.midX, by: scale) }

    static func unscale(_ p: NSPoint, centre c: Double, by k: Double) -> NSPoint { NSPoint(x: c + (p.x - c) / k, y: c + (p.y - c) / k) }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { onMove(local(s)) ? .copy : [] }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { onMove(local(s)) ? .copy : [] }
    override func draggingExited(_ s: NSDraggingInfo?) { _ = onMove(nil) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let urls = s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return onDrop(local(s), urls)
    }
    override func draggingEnded(_ s: NSDraggingInfo) { onEnd() }

    /// Scrolling with the pointer over the Donut is delivered to this window (a local event), so the global monitor never sees it.
    /// A mouse wheel reports lines, a trackpad points: scale the wheel so one notch counts as a flip.
    override func scrollWheel(with e: NSEvent) { onScroll(Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 4)) }
}

/// Owns the Donut. The render loop (a display link) exists only while a spring is moving; hidden or at rest there is
/// no link, no timer and no draw call: pointer moves draw exactly one frame each.
@MainActor
final class DonutController: NSObject {
    /// How the Donut was opened: `drag` = files being dragged (it is the drop target); `gesture` = middle/right button held down (releasing chooses);
    /// `pick` = by the global shortcut (a click chooses); `test` = "Uji Donut" (a click only shows what would have happened).
    enum Mode { case drag, gesture, pick, test }

    var onChoose: (Slice, [URL]) -> Void = { _, _ in }
    private(set) var mode = Mode.drag
    private var outsideClicks: Any?
    private var outsideMoves: Any?
    var settings = AppSettings()
    /// Where Remove BG may be offered (the engine pack and what is installed). nil = what the pack alone permits. "Uji Donut" ignores it: it simulates everything.
    var access: RemoveBGAccess?
    private(set) var state = DonutState()
    private let model = DonutModel()
    private let root: DonutRootView
    private let container = NSView()  // the panel's content: big enough for the scaled ring, the 320-point root sits in its middle
    private let panel: DonutPanel
    private let renderer: GlassRenderer?
    private var link: CADisplayLink?
    private var lastTick = 0.0
    private var urls: [URL] = []
    private var holding = false  // after a drop the Donut stays a moment on "Memproses…"
    private var maskCount = 0
    private var ticks = 0, tickClock = 0.0
    private let logFPS = ProcessInfo.processInfo.environment["PUTARANFILE_FPS"] != nil

    var loopRunning: Bool { link != nil }
    var drawCount: Int { renderer?.drawCount ?? 0 }
    var metalPaused: Bool { root.metal.isPaused }
    var isOnScreen: Bool { panel.isVisible }
    var hasShader: Bool { renderer != nil }
    var panelFrame: NSRect { panel.frame }
    var panelWindowNumber: Int { panel.windowNumber }

    override init() {
        root = DonutRootView(model: model)
        container.frame = root.frame; container.addSubview(root)
        panel = DonutPanel(content: container)
        renderer = GlassRenderer(view: root.metal)  // nil if the MSL fails: the blurred ring still works
        super.init()
        root.onMove = { [weak self] p in self?.pointer(p) ?? false }
        root.onDrop = { [weak self] p, u in self?.drop(at: p, urls: u) ?? false }
        root.onEnd = { [weak self] in self?.hide() }
        root.onScroll = { [weak self] dy in self?.scroll(dy) }
    }

    private var slices: [Slice] { state.side == .a ? model.slicesA : model.slicesB }
    private var radii: (inner: Double, outer: Double) { DonutGeometry.radii(count: slices.count) }

    /// False (and no Donut) when nothing in `urls` is something this app can act on.
    @discardableResult
    func show(at cursor: NSPoint, urls: [URL], mode: Mode = .drag) -> Bool {
        // "Uji Donut" shows every Slice as a simulation and says so; a real Donut shows only what the pack and the installed engines can really do
        let real = access ?? .tier(settings.profile), simulated = mode == .test
        func plan(_ side: Side) -> [Slice] {
            SlicePlanner.slices(side: side, files: urls, settings: settings, access: simulated ? .all : real).map { s in
                guard simulated, case .removeBG(let m) = s.action, !real.allows(m) else { return s }
                var s = s; s.detail = "Simulasi: paketmu belum memuat ini"; return s
            }
        }
        let a = plan(.a), b = plan(.b)
        guard !a.isEmpty else { return false }
        self.urls = urls; holding = false; model.confirm = nil; self.mode = mode
        let n = urls.count
        let kinds = Set(urls.compactMap(MediaKind.of))
        let noun = Set(urls.compactMap(FileClass.of)).count == 1 ? (SlicePlanner.primaryClass(of: urls)?.noun ?? "file") : "file"
        model.summary = simulated ? (real == .all ? "Uji Donut" : "Uji Donut · simulasi lengkap") : "\(n) \(noun)"
        model.slicesA = a; model.slicesB = b
        let s = layout()
        var o = NSPoint(x: cursor.x - s / 2, y: cursor.y - s / 2)
        if let f = (NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main)?.frame {
            o.x = min(max(o.x, f.minX), f.maxX - s); o.y = min(max(o.y, f.minY), f.maxY - s)  // fully on the cursor's screen
        }
        panel.setFrameOrigin(o)
        renderer?.uniforms.light = SIMD2(-50, 70)
        let start: Side = settings.startSide == .b && !b.isEmpty ? .b : .a  // a face that is empty cannot be the start
        mutate { $0.show(media: kinds.count == 1 ? kinds.first : nil, fileCount: n, side: start) }
        if mode == .pick || mode == .test { beginInteractive() }
        Trace.log("donut show mode=\(mode) side=\(start) files=\(n) A=\(a.map(\.title)) B=\(b.map(\.title))")
        return true
    }

    /// Applies Pengaturan (size, glass, flip hint) for the drag that begins now; returns the panel's side length in points.
    private func layout() -> Double {
        let k = settings.donutSize.scale, s = DonutGeometry.size * k
        root.scale = k
        root.setClarity(settings.glassClarity)
        model.ways = settings.flipWays; model.strongHalo = settings.glassClarity == .seimbang
        panel.setContentSize(NSSize(width: s, height: s))
        container.frame = NSRect(x: 0, y: 0, width: s, height: s)
        root.frame = NSRect(x: (s - DonutGeometry.size) / 2, y: (s - DonutGeometry.size) / 2, width: DonutGeometry.size, height: DonutGeometry.size)
        return s
    }

    func hide() { if state.panelOnScreen && !holding { mutate { $0.hide() } } }
    func flip() { if !model.slicesB.isEmpty { mutate { $0.flipSide() } } }
    func scroll(_ dy: Double) {
        Trace.log("scroll dy=\(dy) cooldown=\(state.flipCooldownLeft)")
        if settings.wheelFlips, !model.slicesB.isEmpty { mutate { $0.scroll(dy) } }  // a wheel switched off must not flip, wherever the pointer is
    }
    var isVisible: Bool { state.isVisible }

    // MARK: input

    private func sliceIndex(at p: NSPoint) -> Int? {
        let c = DonutGeometry.size / 2, r = radii
        return SlicePlanner.hit(point: p, center: NSPoint(x: c, y: c), inner: r.inner, outer: r.outer, count: slices.count)
    }

    func pointer(_ p: NSPoint?) -> Bool {
        let idx = p.flatMap(sliceIndex)
        if let p, !holding { let c = DonutGeometry.size / 2; renderer?.uniforms.light = SIMD2(Float(p.x - c), Float(p.y - c)) }
        // a hover change draws via mutate; the same slice with a new light position needs one frame of its own
        if !mutate({ $0.setHover(idx) }) && !state.needsFrames && state.panelOnScreen { redraw() }
        return idx.map { slices[$0].enabled } ?? false
    }

    private func drop(at p: NSPoint, urls: [URL]) -> Bool {
        guard !holding, let i = sliceIndex(at: p), slices[i].enabled, !urls.isEmpty else { return false }
        return choose(i, urls)
    }

    /// Runs slice `i` on `urls` (or, in the test Donut, only says so) and keeps the Donut a moment on its confirmation.
    @discardableResult
    private func choose(_ i: Int, _ urls: [URL]) -> Bool {
        guard !holding, slices.indices.contains(i), slices[i].enabled, !urls.isEmpty else { return false }
        let chosen = slices[i]
        Trace.log("donut choose mode=\(mode) slice=\(chosen.title) files=\(urls.map(\.lastPathComponent))")
        // the job runs without the Donut, so say so before it fades: the label, the menu bar ring and a notification follow
        if mode == .test { model.confirm = "Uji coba: \(chosen.title)" } else { onChoose(chosen, urls); model.confirm = "Memproses \(chosen.title)…" }
        holding = true; panel.ignoresMouseEvents = true
        mutate { $0.cancelHide() }  // the global mouse-up already started fading the Donut out
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self else { return }
            holding = false; panel.ignoresMouseEvents = false; hide()
        }
        return true
    }

    // MARK: pointer without a drag (middle/right button, shortcut, test)

    /// The pointer in the 320-point ring space the slices are laid out in, from a point on the screen.
    func ringPoint(screen p: NSPoint) -> NSPoint {
        DonutRootView.unscale(root.convert(panel.convertPoint(fromScreen: p), from: nil), centre: root.bounds.midX, by: root.scale)
    }

    /// Hover the slice under a screen point (a middle/right gesture in progress, or the pointer over a picked Donut).
    func hover(atScreen p: NSPoint) { if state.isVisible, !holding { _ = pointer(ringPoint(screen: p)) } }

    /// The gesture's button went up, or the Donut was clicked: run the slice under the pointer, or just close.
    func activate(atScreen p: NSPoint) {
        guard state.isVisible, !holding else { return }
        if let i = sliceIndex(at: ringPoint(screen: p)), choose(i, urls) { return }
        hide()
    }

    /// Opened by the shortcut or "Uji Donut": the pointer hovers, a click chooses, a click outside closes. The monitors live exactly as long as the Donut is up.
    private func beginInteractive() {
        endInteractive()
        root.onHover = { [weak self] p in MainActor.assumeIsolated { self?.hover(atScreen: p) } }
        root.onClick = { [weak self] p in MainActor.assumeIsolated { self?.activate(atScreen: p) } }
        // events for other apps' windows (and the desktop): this app never sees them as its own
        outsideMoves = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.hover(atScreen: NSEvent.mouseLocation) }
        }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.activate(atScreen: NSEvent.mouseLocation) }
        }
    }

    private func endInteractive() {
        root.onHover = nil; root.onClick = nil
        [outsideMoves, outsideClicks].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        outsideMoves = nil; outsideClicks = nil
    }

    // MARK: animation

    /// Applies a change; returns false (and does no work at all) when it changed nothing, e.g. a scroll during cooldown.
    @discardableResult
    private func mutate(_ f: (inout DonutState) -> Void) -> Bool {
        let before = state
        f(&state)
        if state.side != before.side { Trace.log("donut side=\(state.side == .a ? "A" : "B")") }
        if state.hover != before.hover { Trace.log("donut hover=\(state.hover.map { "\($0)" } ?? "-")") }
        if state.isVisible != before.isVisible { Trace.log("donut visible=\(state.isVisible)") }
        if before.isVisible && !state.isVisible { endInteractive(); mode = .drag }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { state.settleNow() }
        guard state != before else { return false }
        apply()
        if state.panelOnScreen && !panel.isVisible { panel.orderFrontRegardless() }
        if state.needsFrames { startLink() } else {
            stopLink()
            if state.panelOnScreen { redraw() } else { panel.orderOut(nil) }  // one frame at rest, none when hidden
        }
        return true
    }

    private func apply() {
        model.flip = state.flipValue; model.hover = state.hover; model.side = state.side
        let a = min(max(state.appearValue, 0), 1.0)
        panel.alphaValue = a
        // the frost follows the face that is showing, and ghosts out while the Donut is edge-on (like the shader's slices)
        let count = (state.flipValue < 0.5 ? model.slicesA : model.slicesB).count
        if maskCount != count {  // by slice count, not by side: the next drag may have another number of slices on the same side
            maskCount = count
            root.blur.maskImage = sliceMask(count: count)
        }
        root.blur.alphaValue = root.frost * (0.25 + 0.75 * abs(cos(Double.pi * state.flipValue)))
        let sc = (0.84 + 0.16 * state.appearValue) * root.scale  // springs a little past 1, then settles
        // scale around the ring's centre without touching the layer's anchor point: AppKit owns the layer's position and rewrites it on every frame change
        let c = DonutGeometry.size / 2
        root.layer?.transform = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(c, c, 0), sc, sc, 1), -c, -c, 0)
        guard let r = renderer else { return }
        let list = state.flipValue < 0.5 ? model.slicesA : model.slicesB
        r.uniforms.appear = Float(state.appearValue); r.uniforms.flip = Float(state.flipValue)
        r.uniforms.hoverT = Float(state.hoverT.value); r.uniforms.hover = Int32(state.hover ?? -1)
        r.uniforms.count = Int32(max(list.count, 1))
        let rad = DonutGeometry.radii(count: list.count)
        r.uniforms.radii = SIMD2(Float(rad.inner), Float(rad.outer))
        r.uniforms.enabled = list.enumerated().reduce(0) { $0 | ($1.element.enabled ? 1 << UInt32($1.offset) : 0) }
    }

    private func redraw() { if panel.isVisible { root.metal.draw() } }

    private func startLink() {
        guard link == nil else { return }
        let l = root.displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l; lastTick = 0
    }

    private func stopLink() { link?.invalidate(); link = nil; lastTick = 0 }

    @objc private func tick(_ l: CADisplayLink) {
        let dt = lastTick == 0 ? 1.0 / 60 : l.timestamp - lastTick
        lastTick = l.timestamp
        if logFPS { ticks += 1; if tickClock == 0 { tickClock = l.timestamp }; if l.timestamp - tickClock >= 1 { print("donut fps: \(ticks)"); ticks = 0; tickClock = l.timestamp } }
        mutate { $0.step(dt) }
        if loopRunning { redraw() }
    }
}
