import AppKit
import DonutCore
import SwiftUI

private func ago(_ d: Date) -> String { d.formatted(Date.RelativeFormatStyle(presentation: .named).locale(Locale(identifier: "id_ID"))) }

/// Beranda: a drop zone that reacts to a dragged file, three live status cards, the running queue and the history (or three steps when there is none yet).
struct HomePage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var setup: EngineSetup
    let active: Bool
    let go: (CCTab) -> Void
    let scrollTo: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !setup.status.ready || setup.isRunning { SetupBanner(setup: setup) { go(.engines) }.transition(.opacity) }
            if !model.duplicates.isEmpty { duplicates }
            DropHero(model: model)
            if !model.pending.isEmpty { PendingActions(model: model) }
            if let n = model.notice { CCNote(n, warn: true) }
            strip
            VStack(alignment: .leading, spacing: 16) {
                if !jobs.jobs.isEmpty { queue }
                if !jobs.recent.isEmpty { history } else if jobs.jobs.isEmpty { steps }
            }.id("activity")
        }
        .animation(CC.fast, value: !setup.status.ready || setup.isRunning)  // the banner fades in and out; nothing else here moves on its own
    }

    // MARK: banners

    private var duplicates: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "externaldrive.badge.minus").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Ada salinan ganda dari versi lama (±\(gb(model.duplicates.map(\.bytes).reduce(0, +))))").font(.system(size: 13))
                Text("App sudah membawa file yang sama; yang di folder data tidak terpakai lagi.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Bersihkan") { model.cleanDuplicates() }.controlSize(.small)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(CC.card.fill(Color.orange.opacity(0.10)))
    }

    // MARK: the three cards

    private var strip: some View {
        let s = model.settings, ways = s.openWays, recent = jobs.recent, running = jobs.jobs.filter { $0.state == .running }.count
        let last = recent.first
        return HStack(spacing: 10) {
            StatCard(symbol: "keyboard", label: "Shortcut aktif", value: ways.first ?? "Dimatikan",
                     sub: ways.isEmpty ? "Nyalakan di Pintasan & Gestur" : ways.count > 1 ? "+ \(ways.count - 1) cara lain · balik: \(s.flipWays)" : "Balik sisi: \(s.flipWays)",
                     help: "Buka Pintasan & Gestur") { go(.shortcuts) }
            StatCard(symbol: "cpu", label: "Engine & GPU", value: model.hardware.name,
                     sub: (setup.status.ready ? "Siap dipakai" : "Perlu disiapkan") + (s.device == .cpu ? " · CPU saja" : " · Otomatis"),
                     help: "Buka Engine & Tentang") { go(.engines) }
            StatCard(symbol: "checkmark.circle", label: "Aktivitas",
                     value: running > 0 ? "\(running) berjalan" : recent.isEmpty ? "Belum ada" : "\(recent.filter(\.ok).count) file selesai",
                     sub: last.map { "\($0.label ?? "Terakhir") · \(ago($0.date))" } ?? "Mulai dengan seret file",
                     help: "Lihat antrean dan riwayat") { scrollTo("activity") }
        }
    }

    private struct StatCard: View {
        let symbol: String, label: String, value: String, sub: String, help: String, action: () -> Void
        @State private var hover = false

        var body: some View {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.tint)
                        Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    Text(value).font(.system(size: 14.5, weight: .semibold)).lineLimit(1).truncationMode(.tail).padding(.top, 8)
                    Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 2)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 94, alignment: .topLeading)
                .background(CC.card.fill(Color.primary.opacity(hover ? 0.085 : 0.045)))
                .overlay(CC.card.strokeBorder(hover ? AnyShapeStyle(.tint.opacity(0.65)) : AnyShapeStyle(Color.primary.opacity(0.08)), lineWidth: 1))
                .contentShape(CC.card)
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .animation(CC.fast, value: hover)
            .help(help)
            .accessibilityLabel("\(label): \(value)")
        }
    }

    // MARK: queue and history

    private var queue: some View {
        let running = jobs.jobs.filter { $0.state == .running }.count
        return VStack(alignment: .leading, spacing: 8) {
            Text(running > 0 ? "Sedang berjalan · \(running) aktif, \(jobs.jobs.count - running) antre" : "Antrean").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            CCCard(title: nil, padding: 6) {
                ForEach(Array(jobs.jobs.enumerated()), id: \.element.id) { i, j in
                    JobLine(job: j, live: active) { jobs.cancel(j.id) }
                    if i < jobs.jobs.count - 1 { Divider().padding(.horizontal, 10) }
                }
            }
        }
    }

    private struct JobLine: View {
        let job: Job, live: Bool, cancel: () -> Void

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: symbol(job)).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 5) {
                    Text(job.input.lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    if job.state == .queued {
                        Text("Menunggu giliran · \(job.title)").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    } else {
                        // the ETA changes by the second, so it ticks only while this page is the one on screen
                        if live { TimelineView(.periodic(from: .now, by: 1)) { ctx in detail(ctx.date) } } else { detail(Date()) }
                        if job.isIndeterminate { ProgressView().progressViewStyle(.linear) } else { ProgressView(value: job.pct, total: 100) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: cancel) { Image(systemName: "xmark.circle.fill").font(.system(size: 16)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Batalkan").accessibilityLabel("Batalkan")
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
        }

        private func detail(_ now: Date) -> some View {
            let parts = [job.title, job.media == nil || job.isIndeterminate ? job.verb : stageLabel(job.stage), job.eta(now: now).map(etaText), job.isIndeterminate ? nil : "\(Int(job.pct))%"]
            return Text(parts.compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Riwayat konversi").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            CCCard(title: nil, padding: 6) {
                let shown = Array(jobs.recent.prefix(8))
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, r in
                    HistoryLine(item: r)
                    if i < shown.count - 1 { Divider().padding(.horizontal, 10) }
                }
            }
        }
    }

    private struct HistoryLine: View {
        let item: RecentItem
        @State private var files: [URL] = []
        @State private var size: String?

        var body: some View {
            HStack(spacing: 12) {
                Text(item.ok ? "Selesai" : "Gagal").font(.system(size: 11, weight: .semibold)).foregroundStyle(item.ok ? Color.green : Color.red)
                    .frame(minWidth: 54).padding(.vertical, 3).padding(.horizontal, 6)
                    .background(Capsule().fill((item.ok ? Color.green : Color.red).opacity(0.15)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    Text(item.ok ? [item.label, ago(item.date)].compactMap { $0 }.joined(separator: " · ") : (item.detail ?? "Gagal"))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if item.ok, !files.isEmpty {
                    if let size { Text(size).font(.system(size: 11.5)).foregroundStyle(.secondary) }
                    Button("Buka di Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.tint).help("Tampilkan hasilnya di Finder")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .help(item.ok ? "" : (item.detail ?? ""))
            .task(id: item.id) {  // the disk is looked at once per row, not on every redraw
                let urls = item.outputs.map(URL.init(fileURLWithPath:)).filter { FileManager.default.fileExists(atPath: $0.path) }
                files = urls
                if let f = urls.first, let n = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize { size = ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
            }
        }
    }

    /// No history yet: how it works, in three steps.
    private var steps: some View {
        let s = model.settings, first = s.openWays.first
        let one = first == nil ? ("Siapkan file", "Pemicu Donut mati: pakai kotak seret di atas.")
            : s.modifierWorks && s.dragTriggerEnabled && s.dragModifier != .none ? ("Tahan \(s.dragModifier.title)", "Cara membuka Donut: \(first!).") : ("Pilih caranya", "Cara membuka Donut: \(first!).")
        return CCCard(title: nil, padding: 20) {
            Text("Mulai dalam 3 langkah").font(.system(size: 13, weight: .semibold)).padding(.bottom, 4)
            HStack(alignment: .top, spacing: 16) {
                step(1, "keyboard", one.0, one.1)
                step(2, "arrow.down.doc", "Seret File", "Tarik file atau folder dari Finder atau Desktop.")
                step(3, "circle.circle", "Lepas ke Irisan", "Donut muncul di kursor: lepas di format atau aksi yang kamu mau.")
            }
        }
    }

    private func step(_ n: Int, _ symbol: String, _ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(size: 12.5, weight: .bold)).foregroundStyle(AccentChoice.onFill).frame(width: 26, height: 26).background(Circle().fill(.tint))
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).padding(.top, 12)
            Text(title).font(.system(size: 13.5, weight: .semibold)).padding(.top, 8).padding(.bottom, 2)
            Text(hint).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: the drop zone

/// The hero: dashed at rest; when a file is dragged over it the border lights up in the accent colour with a soft glow, the fill tints and the whole zone
/// grows 1.5 %. It says what is coming (read from the drag pasteboard, which holds the files while a drag is under way). 150 ms, once: nothing pulses.
private struct DropHero: View {
    @ObservedObject var model: AppModel
    @State private var targeted = false
    @State private var incoming: [URL] = []

    private var idleText: String {
        let w = model.settings.openWays
        return w.isEmpty ? "folder juga boleh" : "atau buka Donut dari Finder: " + w.joined(separator: "  ·  ")
    }

    private var title: String {
        guard targeted else { return "Seret file ke sini" }
        guard !incoming.isEmpty else { return "Lepaskan untuk memproses" }
        let noun = SlicePlanner.primaryClass(of: incoming)?.noun ?? "file"
        return "\(incoming.count) \(noun) siap diproses"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack {
            shape.fill(targeted ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(Color.primary.opacity(0.04)))
            shape.strokeBorder(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.26)), style: StrokeStyle(lineWidth: targeted ? 2.4 : 1.6, dash: [6, 5]))
                .shadow(color: targeted ? model.settings.accent.color.opacity(0.5) : .clear, radius: 9)
            VStack(spacing: 5) {
                Image(systemName: targeted ? "arrow.down.circle.fill" : "square.and.arrow.down").font(.system(size: 34, weight: .light))
                    .foregroundStyle(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).padding(.bottom, 2)
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(targeted ? "Lepas di sini, lalu pilih aksinya" : idleText).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                Button("Pilih File…", action: pick).buttonStyle(AccentButtonStyle()).padding(.top, 10)
            }
        }
        .frame(height: 208)
        .scaleEffect(targeted ? 1.015 : 1)
        .animation(.easeOut(duration: 0.15), value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            let group = DispatchGroup(); var urls: [URL] = []
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { urls.append(u) } }; group.leave() }
            }
            group.notify(queue: .main) { model.stage(urls) }
            return true
        }
        .onChange(of: targeted) { _, now in
            incoming = now ? (NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []) : []
        }
        .accessibilityElement(children: .contain)
    }

    private func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.title = "Pilih file"
        if p.runModal() == .OK { model.stage(p.urls) }
    }
}

/// What can be done with the files just dropped: Side A as chips, Side B under "Lainnya".
private struct PendingActions: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let a = SlicePlanner.slices(side: .a, files: model.pending, settings: model.settings, access: model.access)
        let b = SlicePlanner.slices(side: .b, files: model.pending, settings: model.settings, access: model.access)
        CCCard(title: nil) {
            HStack {
                Text("\(model.pending.count) file siap · pilih aksi").font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Button { model.pending = [] } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Tutup").accessibilityLabel("Tutup")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(a) { s in
                    ActionChip(title: s.title, symbol: s.symbol, help: s.detail ?? s.title) { model.choose(s, model.pending) }
                }
                if !b.isEmpty {
                    Menu {
                        ForEach(b) { s in Button(s.title) { model.choose(s, model.pending) } }
                    } label: { Label("Lainnya", systemImage: "ellipsis.circle").font(.system(size: 12.5)).frame(maxWidth: .infinity) }
                    .menuStyle(.borderlessButton).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
                }
            }
        }
    }

    private struct ActionChip: View {
        let title: String, symbol: String, help: String, action: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: action) {
                Label(title, systemImage: symbol).font(.system(size: 12.5, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AnyShapeStyle(.tint.opacity(hover ? 0.26 : 0.14))))
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain).onHover { hover = $0 }.animation(CC.fast, value: hover).help(help)
        }
    }
}
