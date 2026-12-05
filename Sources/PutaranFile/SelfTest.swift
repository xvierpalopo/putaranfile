import AppKit
import DonutCore
import SwiftUI

/// `PutaranFile --selftest`: verifies what a human cannot eyeball. Prints a report, writes Donut screenshots over
/// a light and a dark backdrop (own windows, so no Screen Recording permission), exits 0 only if every check holds.
@MainActor
enum SelfTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) { print("\(ok ? "PASS" : "FAIL")  \(what)"); if !ok { failures += 1 } }
    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func cpu() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    static func run(_ app: AppDelegate) async {
        setvbuf(stdout, nil, _IONBF, 0)
        let d = app.donut
        app.detachGlobalMonitors()
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PUTARANFILE_SELFTEST_OUT"] ?? "docs/m4")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        // 1. shader
        if let dev = MTLCreateSystemDefaultDevice() {
            do {
                let (_, fns) = try GlassRenderer.makePipeline(device: dev)
                check(true, "MSL compiled at run time on \(dev.name); functions \(fns)")
            } catch { check(false, "MSL compile error: \(error)") }
        } else { check(false, "no Metal device") }
        check(MemoryLayout<GlassUniforms>.stride == 48, "uniform struct is 48 bytes, same as the shader's `U` (\(MemoryLayout<GlassUniforms>.stride))")
        check(d.hasShader, "Donut pipeline created")

        // 2. render loop: runs only while animating
        let screen = NSScreen.main!.frame
        let centre = NSPoint(x: screen.midX, y: screen.midY)
        let fakes = [URL(fileURLWithPath: "/tmp/a.mov"), URL(fileURLWithPath: "/tmp/b.mov")]
        let shotsOnly = ProcessInfo.processInfo.environment["PUTARANFILE_SHOTS_ONLY"] != nil
        check(!d.loopRunning && !d.isOnScreen, "idle before first use: no display link, no panel")
        var c0 = d.drawCount
        if !shotsOnly {
        d.show(at: centre, urls: fakes)
        check(d.loopRunning && d.isOnScreen, "show: display link on, panel on screen")
        await wait(1.0)
        let animFrames = d.drawCount - c0
        check(animFrames >= 30, "appear spring drew \(animFrames) frames, then settled")
        check(!d.loopRunning && d.metalPaused && d.isOnScreen, "shown and still: display link OFF, MTKView paused")
        c0 = d.drawCount; let t0 = cpu()
        await wait(2.0)
        check(d.drawCount == c0, "2 s at rest while visible: \(d.drawCount - c0) draws")
        check(cpu() - t0 < 0.02, "2 s at rest while visible: CPU time \(String(format: "%.1f", (cpu() - t0) * 1000)) ms")
        d.flip()
        check(d.loopRunning && d.state.side == .b, "flip (Tab): spring runs, side B")
        await wait(1.0)
        check(!d.loopRunning, "flip settled: loop OFF")
        d.flip(); await wait(1.0)

        // 3. hidden: nothing at all
        d.hide()
        await wait(1.0)
        c0 = d.drawCount
        let t1 = cpu()
        await wait(3.0)
        check(!d.loopRunning && !d.isOnScreen && d.metalPaused, "hidden: no display link, panel ordered out, MTKView paused")
        check(d.drawCount == c0, "3 s hidden: \(d.drawCount - c0) draws (0 GPU submissions)")
        check(cpu() - t1 < 0.02, "3 s hidden: CPU time \(String(format: "%.1f", (cpu() - t1) * 1000)) ms")
        }

        // 4. screenshots over a light and a dark backdrop: dense text and lines, so how clear the glass is can be judged by eye
        print("phase 4")
        func hover(_ i: Int, of n: Int) -> NSPoint {  // centre of slice i, view coordinates (y up)
            let r = DonutGeometry.radii(count: n), m = (r.inner + r.outer) / 2, a = 2 * Double.pi * Double(i) / Double(n), c = DonutGeometry.size / 2
            return NSPoint(x: c + m * sin(a), y: c + m * cos(a))
        }
        func f(_ names: String...) -> [URL] { names.map { URL(fileURLWithPath: "/tmp/\($0)") } }
        let cases: [(String, [URL], Bool, Int?)] = [
            ("A-video", fakes, false, nil), ("A-video-hover", fakes, false, 1), ("B-video", fakes, true, nil),
            ("A-photo", f("a.jpg"), false, nil), ("A-photo-hover", f("a.jpg"), false, 1), ("B-photo", f("a.jpg"), true, nil),
            ("A-audio", f("a.mp3"), false, nil), ("A-pdf", f("a.pdf"), false, nil), ("A-pdf-merge", f("a.pdf", "b.pdf"), false, nil),
            ("A-docx", f("a.docx"), false, nil), ("A-markdown", f("a.md"), false, nil), ("A-sheet", f("a.xlsx"), false, nil),
            ("A-slides", f("a.pptx"), false, nil), ("A-zip", f("a.zip"), false, nil), ("A-mixed", f("a.jpg", "b.pdf"), false, nil),
        ]
        for (name, dark) in [("light", false), ("dark", true)] {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)  // what the system mode would be: the frost follows it
            let w = NSWindow(contentRect: NSRect(x: screen.midX - 300, y: screen.midY - 220, width: 600, height: 440), styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .floating; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Backdrop(dark: dark))
            print("backdrop \(name)")
            w.orderFrontRegardless()
            await wait(0.3)
            for (tag, urls, flip, hv) in cases {
                d.settings = AppSettings(); d.access = .all
                guard d.show(at: centre, urls: urls) else { check(false, "Donut for \(tag)"); continue }
                if flip { d.flip() }
                if let hv { let n = SlicePlanner.slices(side: flip ? .b : .a, files: urls, settings: AppSettings(), access: .all).count; _ = d.pointer(hover(hv, of: n)) }
                await wait(1.2)
                snap(d, to: out.appendingPathComponent("donut_\(name)_\(tag).png"))
                d.hide(); await wait(0.8)
            }
            w.orderOut(nil)
        }
        // Remove BG follows the engine pack: the same video and the same photo under each pack, on the light and the dark backdrop
        for (name, dark) in [("light", false), ("dark", true)] {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let w = NSWindow(contentRect: NSRect(x: screen.midX - 300, y: screen.midY - 220, width: 600, height: 440), styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .floating; w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: Backdrop(dark: dark)); w.orderFrontRegardless()
            await wait(0.3)
            for tier in StorageProfile.allCases {
                for (kind, file) in [("video", "a.mov"), ("photo", "a.jpg")] {
                    d.settings = AppSettings(profile: tier); d.access = .tier(tier)
                    guard d.show(at: centre, urls: [URL(fileURLWithPath: "/tmp/\(file)")]) else { check(false, "Donut for \(kind) @ \(tier.rawValue)"); continue }
                    await wait(1.0)
                    snap(d, to: out.appendingPathComponent("donut_\(name)_pack-\(tier.rawValue)_\(kind).png"))
                    d.hide(); await wait(0.7)
                }
            }
            w.orderOut(nil)
        }
        d.access = nil
        // size and clarity on the real panel: its frame follows the size setting, and the pointer maps back into the 320-point ring space
        var firm = AppSettings(); firm.glassClarity = .seimbang
        var big = AppSettings(); big.donutSize = .besar
        var small = AppSettings(); small.donutSize = .kecil
        NSApp.appearance = NSAppearance(named: .aqua)
        let lightWin = NSWindow(contentRect: NSRect(x: screen.midX - 300, y: screen.midY - 220, width: 600, height: 440), styleMask: .borderless, backing: .buffered, defer: false)
        lightWin.level = .floating; lightWin.isReleasedWhenClosed = false; lightWin.contentView = NSHostingView(rootView: Backdrop(dark: false)); lightWin.orderFrontRegardless()
        await wait(0.3)
        for (tag, st, side) in [("besar", big, 320.0 * 1.25), ("kecil", small, 320.0 * 0.85), ("seimbang", firm, 320.0)] {
            d.settings = st
            guard d.show(at: centre, urls: [URL(fileURLWithPath: "/tmp/a.jpg")]) else { check(false, "Donut for \(tag)"); continue }
            await wait(1.2)
            check(abs(d.panelFrame.width - side) < 0.5 && abs(d.panelFrame.height - side) < 0.5, "\(tag): the panel is \(Int(side)) pt wide (\(Int(d.panelFrame.width)))")
            snap(d, to: out.appendingPathComponent("donut_light_photo_\(tag).png"))
            d.hide(); await wait(0.8)
        }
        lightWin.orderOut(nil)
        let mid = DonutRootView.unscale(NSPoint(x: 160 + 130, y: 160), centre: 160, by: 1.25)
        check(abs(mid.x - (160 + 104)) < 0.001 && abs(mid.y - 160) < 0.001, "pointer 130 pt from the centre on a 1.25 Donut is 104 pt in ring space (inside the 112 outer radius)")
        await popoverShots(out)
        print(failures == 0 ? "SELFTEST OK" : "SELFTEST FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }

    /// Text, rules and colour blocks: the kind of thing that sits behind the Donut in real life.
    struct Backdrop: View {
        let dark: Bool
        var body: some View {
            let fg: Color = dark ? .white : .black
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: dark ? [Color(red: 0.02, green: 0.03, blue: 0.08), Color(red: 0.10, green: 0.12, blue: 0.24)]
                                            : [Color(white: 0.99), Color(red: 0.96, green: 0.93, blue: 0.86)], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(0..<19, id: \.self) { i in
                        Text("\(i + 1)  Laporan penjualan kuartal \(i % 4 + 1): sepatu, tas, dan aksesori — total \(1200 + i * 137) unit")
                            .font(.system(size: 14, weight: i % 5 == 0 ? .bold : .regular, design: .monospaced)).foregroundStyle(fg)
                        Rectangle().fill(fg.opacity(0.35)).frame(height: 1)
                    }
                }.padding(18)
                HStack(spacing: 0) { Color.red; Color.orange; Color.yellow; Color.green; Color.blue; Color.purple }.frame(width: 600, height: 26).offset(y: 207)
            }.frame(width: 600, height: 440)
        }
    }

    /// The real PopoverView fed by a real JobCenter (fake sidecars: `sh` printing NDJSON), in light and dark.
    static func popoverShots(_ out: URL) async {
        let jobs = JobCenter(store: RecentStore(url: nil)) { job, _ in
            let name = job.input.lastPathComponent
            let script = name.hasPrefix("ok") ? #"echo '{"event":"done","outputs":["/tmp/ok.png"],"elapsed_s":3}'"#
                : name.hasPrefix("bad") ? #"echo '{"event":"error","code":"E_INPUT","message":"Gambar tidak bisa dibaca."}'; exit 2"#
                : #"echo '{"event":"progress","stage":"matting","pct":45}'; sleep 30"#
            return ProcessRunner(executable: "/bin/sh", arguments: ["-c", script], killGrace: 1)
        }
        let model = AppModel(jobs: jobs)
        jobs.submit(["ok-sepatu.jpg", "bad-scan.jpg", "ok-tas-kulit-coklat.png", "ok-jam-tangan.jpg", "ok-kacamata.jpg"].map { URL(fileURLWithPath: "/tmp/\($0)") },
                    action: .removeBG(.photo), preset: .hevcAlpha)
        await wait(1.5)
        jobs.submit([URL(fileURLWithPath: "/tmp/foto-produk.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        jobs.submit([URL(fileURLWithPath: "/tmp/klip-iklan-musim-panas.mov")], action: .removeBG(.video), preset: .prores4444)
        await wait(2.2)
        check(jobs.jobs.map(\.state) == [.running, .queued] && jobs.recent.count == 5, "popover data: 1 running, 1 queued (video waits), 5 recent (\(jobs.recent.count))")
        for (name, appearance, tab) in [("light", NSAppearance.Name.aqua, AppModel.Tab.main), ("dark", .darkAqua, .main), ("settings_light", .aqua, .settings),
                                        ("settings_dark", .darkAqua, .settings), ("chips_light", .aqua, .main), ("chips_dark", .darkAqua, .main),
                                        ("quick_light", .aqua, .main), ("quick_dark", .darkAqua, .main)] {
            model.tab = tab
            model.showQuickSetup = name.hasPrefix("quick")
            if name.hasPrefix("chips") { model.stage([URL(fileURLWithPath: "/tmp/laporan.pdf"), URL(fileURLWithPath: "/tmp/kontrak.pdf")]) } else { model.pending = [] }
            let host = NSHostingView(rootView: PopoverView(model: model, jobs: jobs))
            let size = host.fittingSize
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 120), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: appearance); w.contentView = host; w.level = .floating; w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            await wait(0.6)
            // only this window's own pixels (never the screen behind it: other apps' content must not end up in a file)
            guard let img = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.bestResolution, .boundsIgnoreFraming]) else { check(false, "popover snapshot"); continue }
            let url = out.appendingPathComponent("popover_\(name).png")
            check((try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: url)) != nil, "snapshot \(url.path) \(img.width)x\(img.height)")
            w.orderOut(nil)
        }
        await controlCenterShots(out, model: model, jobs: jobs)
        await flowShots(out, jobs: jobs)
        await pageStackHitTest()
        jobs.cancelAll()
        await wait(1.5)
        check(jobs.jobs.isEmpty, "cancelAll leaves no jobs")
    }

    /// Own pixels of one window (never the screen behind it).
    /// Regression: the pages of the Control Center are hosting views stacked in one view, the visible one under the hidden ones that were built after it.
    /// A hidden hosting view still answered the hit test wherever its own SwiftUI tree had something clickable, so it swallowed the clicks of the page in
    /// front (every switch, chip and button of the visible page stopped responding). Here the hidden page has a hit area over its whole surface.
    static func pageStackHitTest() async {
        let stack = PageStackView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let make: (CCTab, PageFlag) -> AnyView = { t, _ in AnyView(Color.clear.contentShape(Rectangle()).onTapGesture {}.accessibilityLabel("page \(t.rawValue)")) }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = stack
        stack.update(tab: .home, built: [.home], make: make)
        stack.update(tab: .home, built: [.home, .general, .engines], make: make)  // built later: above the visible one
        stack.layoutSubtreeIfNeeded()
        await wait(0.3)
        func host(of v: NSView?) -> NSView? { var c = v; while let x = c { if x.superview === stack { return x }; c = x.superview }; return nil }
        let hidden = stack.subviews.filter(\.isHidden).count
        let inside = NSPoint(x: 200, y: 150)  // in the superview's (here the content view's) coordinates
        let hit = stack.hitTest(stack.convert(inside, to: stack.superview))
        check(hidden == 2 && stack.subviews.count == 3, "page stack: three pages, two of them hidden and above the visible one")
        check(host(of: hit).map { !$0.isHidden } ?? false, "page stack: a click lands on the visible page, not on a hidden page above it")
        stack.update(tab: .engines, built: [.home, .general, .engines], make: make)
        let hit2 = stack.hitTest(stack.convert(inside, to: stack.superview))
        check(host(of: hit2).map { !$0.isHidden } ?? false, "page stack: after a tab change the new page takes the clicks")
    }

    static func shot(_ w: NSWindow, to url: URL, _ what: String) {
        guard let img = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.bestResolution, .boundsIgnoreFraming]) else { check(false, "snapshot \(what)"); return }
        check((try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: url)) != nil, "snapshot \(url.path) \(img.width)x\(img.height)")
    }

    /// The real Control Center in every page, light and dark. Settings are only read, never written (the self-test must not touch the user's defaults);
    /// the Donut page's customised layout and the clarity choices are shown through `LiveDonut` with throwaway settings.
    static func controlCenterShots(_ out: URL, model: AppModel, jobs: JobCenter) async {
        model.showQuickSetup = false; model.pending = []; model.tab = .main
        // brand: the logo must load (a missing file would leave empty squares in the sidebar and About), the menu-bar glyph must be a template of real size
        check((Brand.logo?.size.width ?? 0) > 0, "logo loads (\(Int(Brand.logo?.size.width ?? 0)) pt)")
        let glyph = DonutGlyph.menuBarImage()
        check(glyph.isTemplate && glyph.size.width >= 16 && glyph.size.height >= 16, "menu-bar glyph is a template image \(Int(glyph.size.width))x\(Int(glyph.size.height))")
        check(!DonutGlyph.paths(in: CGRect(x: 0, y: 0, width: 18, height: 18)).isEmpty, "glyph has paths")
        check(AccentChoice.ungu.color != AccentChoice.navy.color && AppSettings().accent == .ungu, "default accent is purple")
        // global shortcut: a real Carbon registration, a real key event reaching the handler, then the same combination refused the second time
        // (the app has one GlobalHotkey; a second instance in a test installs its own handler, which would swallow the press, so it comes last)
        do {
            let a = GlobalHotkey()
            check(a.register(.default) == nil, "\(Shortcut.default.text) registers with the system")
            var pressed = 0
            a.onPress = { pressed += 1 }
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(Shortcut.default.keyCode), keyDown: down)
                e?.flags = [.maskControl, .maskShift]; e?.post(tap: .cghidEventTap)
            }
            await wait(0.6)
            check(pressed == 1, "a real \(Shortcut.default.text) key event reaches the handler (\(pressed) press)")
            check(GlobalHotkey().register(.default) == .taken, "the same combination registered twice is refused as taken")
            a.unregister()
            check(a.registered == nil, "unregister releases it")
            print("INFO  system conflict for \(Shortcut.default.text): \(SystemShortcuts.conflict(for: .default) ?? "none")")
        }
        for dark in [false, true] {
            for tab in CCTab.allCases {
                let host = NSHostingView(rootView: ControlCenterView(model: model, jobs: jobs, tab: tab))
                let w = NSWindow(contentRect: NSRect(x: 60, y: 80, width: 1020, height: 660), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false
                w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.level = .floating
                w.orderFrontRegardless()
                await wait(0.7)
                shot(w, to: out.appendingPathComponent("control_\(tab.rawValue)_\(dark ? "dark" : "light").png"), "control center \(tab.rawValue)")
                w.orderOut(nil)
            }
        }
        // every page in full height (the window is as tall as the page): what sits below the fold must not clip or overlap either
        if ProcessInfo.processInfo.environment["PUTARANFILE_TALL"] != nil {
            for dark in [false, true] {
                for tab in CCTab.allCases {
                    let host = NSHostingView(rootView: ControlCenterView(model: model, jobs: jobs, tab: tab))
                    let sc = NSScreen.screens[0].frame
                    let w = NSWindow(contentRect: NSRect(x: 40, y: sc.maxY - 1800, width: 1020, height: 1800), styleMask: .borderless, backing: .buffered, defer: false)
                    w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.level = .floating
                    w.orderFrontRegardless()
                    await wait(0.8)
                    shot(w, to: out.appendingPathComponent("tall_\(tab.rawValue)_\(dark ? "dark" : "light").png"), "tall \(tab.rawValue)")
                    w.orderOut(nil)
                }
            }
        }
        // Donut editor with a customised layout, and the two glass clarities on the same backdrop
        var custom = AppSettings(); custom.layout.setHidden("convert-pdf", true, in: .foto); custom.layout.setOrder(["convert-webp", "compress"], in: .foto)
        var firm = custom; firm.glassClarity = .seimbang; firm.donutSize = .besar
        for (name, st) in [("bening", custom), ("seimbang", firm)] {
            let host = NSHostingView(rootView: HStack(spacing: 12) { LiveDonut(settings: st, category: .foto, side: .a); LiveDonut(settings: st, category: .foto, side: .b) }.padding(12))
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 120), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            w.contentView = host; w.level = .floating; w.isReleasedWhenClosed = false; w.orderFrontRegardless()
            await wait(0.7)
            shot(w, to: out.appendingPathComponent("livedonut_\(name).png"), "live donut \(name)")
            w.orderOut(nil)
        }
        check(custom.layout.apply(DonutCategory.foto.editorSlices(side: .a, settings: custom), in: .foto).map(\.id).first == "convert-webp", "customised layout reaches the preview")
        // an open, idle Control Center must cost nothing: every page built, nothing animating, no timer
        do {
            let host = NSHostingView(rootView: ControlCenterView(model: model, jobs: jobs, tab: .home))
            let w = NSWindow(contentRect: NSRect(x: 60, y: 80, width: 1020, height: 660), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.contentView = host; w.level = .floating
            w.orderFrontRegardless()
            await wait(2.5)  // pages pre-build one after another
            jobs.cancelAll(); await wait(1.5)  // a running job ticks the ETA once a second, on purpose; idle means no job
            let c0 = cpu(); await wait(4.0); let used = cpu() - c0
            check(used < 0.04, String(format: "idle Control Center: %.1f ms CPU over 4 s (%.2f%%)", used * 1000, used / 4 * 100))
            w.orderOut(nil)
        }
    }

    /// The v0.4.0 screens: the compact setup banner, the video size card, the engine pack with its two-step question, light and dark. A model of its own that
    /// never writes the user's defaults, over an empty runtime so the banner has something to say.
    static func flowShots(_ out: URL, jobs: JobCenter) async {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("pf-shots-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        let m = AppModel(jobs: jobs, settings: AppSettings(), engine: EngineSetup(runner: SetupRunner(env: ["PUTARANFILE_HOME": empty.path]), profile: .full))
        m.persistsSettings = false
        m.showQuickSetup = false
        m.settings.profile = .full; m.settings.videoResolution = .p480
        check(!m.engine.status.ready && m.engine.status.canPrepare == false || !m.engine.status.ready, "empty runtime: the banner has something to say")
        guard case .ask(let first) = PackChange.start(current: .full, target: .photo, disk: PackChange.Disk(video: 1_170_000_000, photo: 0)),
              case .ask(let both) = PackChange.start(current: .full, target: .core, disk: PackChange.Disk(video: 1_170_000_000, photo: 1_100_000_000)) else { check(false, "pack plans"); return }
        let second = PackChange.reduce(both, .askDelete).next
        check(second != nil, "Hapus File AI… leads to the second question")
        let shots: [(String, CCTab, PackChange.Step?)] = [("home-banner", .home, nil), ("general-size", .general, nil), ("engines", .engines, nil),
                                                        ("dialog1", .engines, first), ("dialog2", .engines, second)]
        for dark in [false, true] {
            for (name, tab, step) in shots {
                m.packStep = step
                let host = NSHostingView(rootView: ControlCenterView(model: m, jobs: jobs, tab: tab))
                let w = NSWindow(contentRect: NSRect(x: 60, y: 40, width: 1020, height: name == "general-size" ? 1180 : 760), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false
                w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.level = .floating
                w.orderFrontRegardless()
                await wait(0.8)
                shot(w, to: out.appendingPathComponent("flow_\(name)_\(dark ? "dark" : "light").png"), "flow \(name)")
                w.orderOut(nil)
            }
        }
        m.packStep = nil
    }

    static func snap(_ d: DonutController, to url: URL) {
        let f = d.panelFrame, h = NSScreen.screens[0].frame.height  // CG coordinates: origin top-left of the primary screen
        let r = CGRect(x: f.minX, y: h - f.maxY, width: f.width, height: f.height)
        guard let img = CGWindowListCreateImage(r, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution]) else { check(false, "snapshot \(url.lastPathComponent)"); return }
        let rep = NSBitmapImageRep(cgImage: img)
        check((try? rep.representation(using: .png, properties: [:])?.write(to: url)) != nil, "snapshot \(url.path) \(img.width)x\(img.height)")
    }
}
