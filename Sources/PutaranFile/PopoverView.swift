import AppKit
import Combine
import DonutCore
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Tab: String, CaseIterable { case main = "Utama", settings = "Pengaturan" }

    let jobs: JobCenter
    let engine: EngineSetup
    let hardware = Hardware.detect()
    @Published var showQuickSetup: Bool  // First-Run Quick Setup: on first launch, and whenever Pengaturan reopens it
    @Published var usage: StorageUsage?  // nil while the folders are being measured
    @Published var storageNote: String?
    @Published var duplicates: [Duplicate] = []  // copies in app data that the app package already carries (found after an upgrade from v0.2.0)
    @Published var quickActionNote: String?
    @Published var quickActionInstalled = QuickAction.isInstalled()
    @Published var trusted = AXIsProcessTrusted()
    @Published var notice: String?
    @Published var tab = Tab.main
    @Published var pending: [URL] = []  // dropped on the Popover, waiting for an action chip
    @Published var loginNote: String?
    @Published private(set) var installed: InstalledEngines  // which AI engines are really on disk (the Donut shows Remove BG only for those the pack includes)
    @Published var packStep: PackChange.Step?  // the question on screen while moving to a smaller pack (nil = none)
    @Published private(set) var packBusy = false  // measuring the disk, or deleting
    @Published var packNote: String?  // what the last pack change did, in words
    @Published private(set) var freeBytes: Int64?  // free space where the runtime lives
    @Published private(set) var homeReset = 0  // the Control Center bumps it when the window comes back from the menu bar: it opens on Beranda
    private var statusWatch: AnyCancellable?
    @Published var shortcutNote: String?  // why the global shortcut is not (or only warily) working: taken by another app, a system shortcut…
    @Published var finderNote: String?  // the last problem reading Finder's selection (permission, nothing selected…)
    @Published var finderAccess = FinderSelection.Access.undetermined
    @Published var shortcutRecording = false { didSet { if shortcutRecording != oldValue { onShortcutRecording() } } }  // the old combination is released while a new one is recorded
    var onShortcutRecording: () -> Void = {}
    var testDonut: () -> Void = {}  // wired by the AppDelegate: the interactive sample Donut at the pointer
    var openControlCenter: () -> Void = {}  // wired by the AppDelegate: the Popover and the menu bar both open the same window
    var onSettingsChange: (_ old: AppSettings, _ new: AppSettings) -> Void = { _, _ in }  // look, Dock icon: applied by the AppDelegate
    var persistsSettings = true  // the self-test turns it off: its screenshots may change a setting without writing the user's defaults
    @Published var settings: AppSettings {
        didSet {
            if persistsSettings { settings.save() }
            if settings.profile != oldValue.profile { engine.refresh(profile: settings.profile) }
            onSettingsChange(oldValue, settings)
        }
    }

    init(jobs: JobCenter, settings: AppSettings = .load(installed: Setup.installedProfile()), engine: EngineSetup? = nil) {
        self.jobs = jobs
        self.settings = settings
        self.engine = engine ?? EngineSetup(profile: settings.profile)
        installed = Setup.installedEngines()
        freeBytes = Runtime.freeBytes(at: Runtime.home())
        showQuickSetup = !settings.hasCompletedOnboarding
        scanDuplicates()  // once at startup; the hashes are cached, so a later launch costs nothing
        // an install that finishes, a cancelled one, a deletion: the Donut follows what is on disk without being told
        statusWatch = self.engine.$status.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshInstalled() } } }
    }

    /// Where Remove BG may be offered right now: the chosen pack AND an installed engine.
    var access: RemoveBGAccess { .resolve(tier: settings.profile, installed: installed) }

    func refreshInstalled() {
        let now = Setup.installedEngines()
        if now != installed { installed = now }
    }

    func refreshFree() { freeBytes = Runtime.freeBytes(at: Runtime.home()) }

    /// A new window starts on Beranda, wherever the last one was left.
    func resetControlCenterTab() { homeReset += 1 }

    // MARK: engine pack (Konversi saja / + Remove BG Foto / + Foto & Video)

    /// The user picked a pack. Bigger or equal: it just changes. Smaller while its AI files are on disk: two questions first (`PackChange`);
    /// nothing is ever deleted without the second yes.
    func requestProfile(_ p: StorageProfile) {
        guard p != settings.profile, !packBusy, packStep == nil else { return }
        packNote = nil
        let current = settings.profile
        guard p.rank < current.rank else { settings.profile = p; return }
        packBusy = true
        Task {
            let disk = await Task.detached(priority: .userInitiated) { Storage.packDisk() }.value
            packBusy = false
            switch PackChange.start(current: current, target: p, disk: disk) {
            case .apply(let target): settings.profile = target
            case .ask(let step): packStep = step
            }
        }
    }

    func packEvent(_ e: PackChange.Event) {
        guard let step = packStep, !packBusy else { return }
        let r = PackChange.reduce(step, e)
        packStep = r.next
        switch r.effect {
        case nil: break
        case .apply(let target)?:
            settings.profile = target
            packNote = DeleteCopy.keptNote(step.plan, size: gb)
        case .abort?: packNote = nil
        case .deleteThenApply(let plan, let target)?:
            packBusy = true
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) { try PackChange.delete(plan) }.value
                    settings.profile = target
                    packNote = DeleteCopy.deletedNote(plan, size: gb)
                } catch { packNote = DeleteCopy.failedNote("\(error)") }  // the pack stays, so nothing says one thing and does another
                packBusy = false
                engine.refresh(profile: settings.profile); refreshInstalled(); refreshFree(); refreshUsage(); scanDuplicates()  // the numbers on screen follow at once
            }
        }
    }

    func scanDuplicates() { Task { duplicates = await Task.detached(priority: .utility) { Storage.duplicates() }.value } }

    /// Offered, never automatic: the user's click plus the confirmation of `remove`.
    func cleanDuplicates() {
        let d = duplicates
        remove(DeleteCopy.duplicates(d.map(\.title).joined(separator: ", "), bytes: d.map(\.bytes).reduce(0, +), size: gb)) { try Storage.removeDuplicates(d) }
    }

    /// Writes the Finder workflow, then opens the System Settings pane where the user ticks it (macOS keeps that switch per user).
    func installQuickAction() {
        do {
            try QuickAction.install()
            quickActionInstalled = true
            quickActionNote = "Terpasang. Di System Settings › Extensions › Finder, centang “\(QuickAction.name)”."
            if let u = URL(string: QuickAction.settingsURL) { NSWorkspace.shared.open(u) }
        } catch { quickActionNote = "Gagal memasang: \(error)" }
    }

    /// "Simpan & Siapkan Engine" (install = true) or "Simpan & Lewati Dulu": the choices are already in `settings` (saved on every change).
    func finishQuickSetup(install: Bool) {
        settings.hasCompletedOnboarding = true
        showQuickSetup = false
        tab = .main
        engine.refresh(profile: settings.profile)
        if install, engine.status.canPrepare { engine.start(profile: settings.profile) }
    }

    /// Measures again in the background. The numbers on screen stay until the new ones arrive (nothing collapses into "Menghitung…" and grows back):
    /// only the very first measurement shows the placeholder.
    func refreshUsage() {
        Task { usage = await Task.detached { Storage.usage() }.value }
    }

    /// Deleting is the user's click plus this confirmation; `Storage` itself refuses to leave the PutaranFile folder or follow a symlink.
    func remove(_ c: DeleteCopy.Confirm, _ action: @escaping () throws -> Void) {
        let a = NSAlert()
        a.messageText = c.title
        a.informativeText = c.message
        a.addButton(withTitle: c.button); a.addButton(withTitle: DeleteCopy.cancelButton)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { try action(); storageNote = c.done } catch { storageNote = "\(error)" }
        engine.refresh(profile: settings.profile)
        refreshUsage()
        scanDuplicates()
    }

    /// Remove BG on photos and videos; the video format and edge mode come from Pengaturan. What the pack (or a missing engine) does not cover is
    /// not started: it would only fail. Returns false when something was refused (the caller can then show the window that says why).
    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        let acc = access, kinds = Set(urls.compactMap(MediaKind.of))
        let refused = [Media.photo, .video].filter { kinds.contains($0) && !acc.allows($0) }
        let reasons = refused.compactMap { RemoveBGAccess.whyNot($0, tier: settings.profile, installed: installed) }
        let skipped = jobs.submitRemoveBG(urls.filter { MediaKind.of($0).map(acc.allows) ?? true }, settings: settings)
        let other = skipped.count
        notice = ((reasons + (other == 0 ? [] : ["\(other) file dilewati: hanya foto dan video."])).joined(separator: " ")).nilIfEmpty
        return reasons.isEmpty
    }

    /// A drop on the Popover: show what can be done with it (the same Slices as the Donut) instead of guessing.
    func stage(_ urls: [URL]) {
        pending = urls
        notice = SlicePlanner.slices(side: .a, files: urls, settings: settings, access: access).isEmpty ? "Belum ada aksi untuk jenis file ini." : nil
    }

    /// A Slice or a chip was chosen for `urls`: run it, and remember it so the favourite conversions move up on Side A.
    func choose(_ s: Slice, _ urls: [URL]) {
        if case .removeBG(let m) = s.action, let why = RemoveBGAccess.whyNot(m, tier: settings.profile, installed: installed) { notice = why; pending = []; return }
        var files = urls
        let cls = SlicePlanner.primaryClass(of: urls)
        if case .convert(let f) = s.action {  // same kind of file as the Donut offered, and not already in the target format
            files = urls.filter { FileClass.of($0) == cls && FileClass.format(of: $0) != f }
            if let cls { settings.usage.record(cls, f) }
        }
        let skipped = jobs.submit(files, action: s.action, preset: s.preset, settings: settings)
        let n = urls.count - files.count + skipped.count
        notice = n == 0 ? nil : "\(n) file dilewati: jenisnya tidak cocok untuk \(s.title)."
        pending = []
    }

    /// Launch at Login through `SMAppService.mainApp` (no helper app, no admin rights). The system's answer is the truth: a refusal or a
    /// pending approval in System Settings is shown, and the switch follows what the system really has.
    func setLaunchAtLogin(_ on: Bool) {
        loginNote = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { loginNote = "Gagal mengubah item login: \(error.localizedDescription)" }
        syncLaunchAtLogin()
        if on, SMAppService.mainApp.status == .requiresApproval { loginNote = "Setujui PutaranFile di System Settings › Umum › Item Login." }
    }

    /// Reads the real state (the user can also switch it in System Settings).
    func syncLaunchAtLogin() {
        let on = SMAppService.mainApp.status == .enabled
        if settings.launchAtLogin != on { settings.launchAtLogin = on }
    }

    /// Asks macOS (once) whether PutaranFile may read Finder's selection; the system dialog appears only the first time.
    func requestFinderAccess() {
        Task {
            finderAccess = await FinderSelection.access(prompt: true)
            if finderAccess == .granted { finderNote = nil }
        }
    }

    func refreshFinderAccess() { Task { finderAccess = await FinderSelection.access(prompt: false) } }

    func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func chooseOutputFolder() {
        let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = "Pilih Folder"
        if p.runModal() == .OK, let u = p.url { settings.outputFolder = u }
    }
}

extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

func stageLabel(_ s: String) -> String {
    ["mask": "Mencari objek", "matting": "Memisahkan latar", "encode": "Menyimpan", "download": "Mengunduh"][s] ?? "Memproses"
}

func symbol(_ job: Job) -> String {
    job.isIndeterminate ? "arrow.triangle.2.circlepath" : job.media == .video ? "film" : job.media == .photo ? "photo" : "doc"
}

func etaText(_ s: TimeInterval) -> String { s >= 90 ? "±\(Int((s / 60).rounded())) mnt" : "±\(max(Int(s.rounded()), 1)) dtk" }

struct JobRow: View {
    let job: Job
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(job))
                .frame(width: 18).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.input.lastPathComponent).lineLimit(1).truncationMode(.middle)
                if job.state == .queued {
                    Text("Menunggu giliran · \(job.title)").font(.caption).foregroundStyle(.secondary)
                } else {
                    // ticks once a second, and only while the popover is on screen
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text([job.title, job.media == nil || job.isIndeterminate ? job.verb : stageLabel(job.stage), job.eta(now: ctx.date).map(etaText)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if job.isIndeterminate { ProgressView().progressViewStyle(.linear) } else { ProgressView(value: job.pct, total: 100) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: cancel) { Image(systemName: "xmark.circle.fill").imageScale(.large) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Batalkan").accessibilityLabel("Batalkan")
        }
    }
}

/// Fixed height: two text lines (name, caption) + room, so a timestamp is never clipped.
let recentRowHeight = 40.0

struct RecentRow: View {
    let item: RecentItem

    var body: some View {
        let files = item.outputs.map(URL.init(fileURLWithPath:)).filter { FileManager.default.fileExists(atPath: $0.path) }
        HStack(spacing: 10) {
            Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(item.ok ? .green : .orange).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(item.ok ? [item.label, item.date.formatted(Date.RelativeFormatStyle(presentation: .named).locale(Locale(identifier: "id_ID")))]
                                .compactMap { $0 }.joined(separator: " · ")
                             : (item.detail ?? "Gagal"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.ok && !files.isEmpty {
                Button { NSWorkspace.shared.activateFileViewerSelecting(files) } label: { Image(systemName: "magnifyingglass.circle") .imageScale(.large) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Tampilkan di Finder").accessibilityLabel("Tampilkan di Finder")
            }
        }
        .frame(height: recentRowHeight)
        .help(item.ok ? "" : (item.detail ?? ""))
    }
}

struct DropZone: View {
    @ObservedObject var model: AppModel
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 20, weight: .light))
            Text("Lepas file atau folder di sini, lalu pilih aksinya").font(.callout).multilineTextAlignment(.center)
            Button("Pilih File…") {
                let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = true
                if p.runModal() == .OK { model.stage(p.urls) }
            }
            .controlSize(.small)
        }
        .foregroundStyle(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .frame(maxWidth: .infinity, minHeight: 104)
        .background(RoundedRectangle(cornerRadius: 14).fill(targeted ? AnyShapeStyle(.tint.opacity(0.10)) : AnyShapeStyle(Color.primary.opacity(0.04))))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.25)),
                                                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            let group = DispatchGroup(); var urls: [URL] = []
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { urls.append(u) } }; group.leave() }
            }
            group.notify(queue: .main) { model.stage(urls) }
            return true
        }
    }
}

/// What can be done with the files dropped on the Popover: Side A as chips, Side B under "Lainnya".
struct Chips: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let a = SlicePlanner.slices(side: .a, files: model.pending, settings: model.settings, access: model.access)
        let b = SlicePlanner.slices(side: .b, files: model.pending, settings: model.settings, access: model.access)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(model.pending.count) file · pilih aksi").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { model.pending = [] } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Tutup").accessibilityLabel("Tutup")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(a) { s in
                    Button { model.choose(s, model.pending) } label: { Label(s.title, systemImage: s.symbol).lineLimit(1).frame(maxWidth: .infinity) }
                        .help(s.detail ?? s.title)
                }
                if !b.isEmpty {
                    Menu("Lainnya") { ForEach(b) { s in Button(s.title) { model.choose(s, model.pending) } } }
                }
            }
            .controlSize(.small)
        }
    }
}

func gb(_ b: Int64) -> String {
    let f = ByteCountFormatter(); f.countStyle = .file; f.allowsNonnumericFormatting = false  // "0 KB", never "Zero KB"
    return f.string(fromByteCount: b)
}

func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        content()
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
}

/// "Sudah termasuk di app" when the app package covers the profile (nothing to download), "Terpasang" for an earlier install, else what it would download.
private func profileState(_ p: StorageProfile) -> String {
    let st = Setup.status(profile: p)
    if st.ready { return st.items.allSatisfy(\.bundled) ? "Sudah termasuk di app" : "Terpasang" }
    return "unduh ±\(gb(Setup.downloadBytes(profile: p)))"
}

/// The three engine packages as radio rows (Quick Setup and the Control Center's Engine page). A smaller pack than the current one goes through
/// `AppModel.requestProfile`, which asks before it touches any AI file on disk.
struct ProfileChoice: View {
    @ObservedObject var model: AppModel
    var noteLines = 2  // how many lines the result note may take; the slot keeps that height whether there is a note or not (the wide Control Center card needs 1)

    var body: some View {
        ForEach(StorageProfile.allCases, id: \.self) { p in
            let on = model.settings.profile == p
            Button { model.requestProfile(p) } label: {
                HStack(alignment: .top, spacing: 10) {
                    RadioDot(on: on).padding(.top, 1.5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(p.title) · \(profileState(p))").font(.callout).lineLimit(1)
                        Text(p.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(model.packBusy)
            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        }
        Text("Ruang kosong: \(model.freeBytes.map(gb) ?? "—")").font(.caption2).foregroundStyle(.tertiary)
        // "Memeriksa file AI di disk…" and the note of the last change share ONE slot of a fixed height, last in the card: neither appearing nor going away moves anything
        ZStack(alignment: .topLeading) {
            Text(String(repeating: "\n", count: noteLines - 1) + " ").font(.system(size: 11.5)).hidden()  // reserves the lines
            if model.packBusy {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Memeriksa file AI di disk…").font(.system(size: 11.5)).foregroundStyle(.secondary) }
            } else if let n = model.packNote {
                Text(n).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(noteLines).help(n)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// One screen with everything that matters, already filled with smart defaults: what runs where, how much disk to give, the four
/// main settings. Shown once on first launch (`hasCompletedOnboarding`) and from Pengaturan at any time.
struct QuickSetupView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Selamat datang di PutaranFile").font(.headline)
                Text("Semua sudah terisi pilihan yang disarankan. Bisa diubah nanti di Pengaturan.").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    card("Perangkat dan akselerasi") {
                        Label(model.hardware.name, systemImage: "cpu").font(.callout)
                        ForEach(model.hardware.lines(mode: model.settings.device), id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        CCChoice(options: DeviceMode.allCases, selection: model.settings.device, title: \.title, pick: { model.settings.device = $0 }, minWidth: 120)
                    }
                    card("Paket engine (hemat penyimpanan)") { ProfileChoice(model: model) }
                    card("Pengaturan utama") {
                        Text("Tingkat kompresi").font(.caption)
                        CCChoice(options: CompressLevel.allCases, selection: model.settings.compress, title: \.title, pick: { model.settings.compress = $0 }, minWidth: 84)
                        Text("Format video Remove BG").font(.caption)
                        CCChoice(options: VideoPreset.offered, selection: model.settings.video, title: \.shortTitle, pick: { model.settings.video = $0 }, minWidth: 100)
                        Text("Ketajaman potongan").font(.caption)
                        CCChoice(options: EdgeMode.allCases, selection: model.settings.edge, title: \.title, pick: { model.settings.edge = $0 }, minWidth: 84)
                        OutputFolderPicker(model: model)
                    }
                    card("Finder") { QuickActionButton(model: model) }
                }
            }
            .frame(height: 400)
            VStack(spacing: 6) {
                if model.engine.status.ready {  // everything the chosen profile needs is already here: review the defaults and go
                    Button { model.finishQuickSetup(install: false) } label: { Text("Mulai Pakai").frame(maxWidth: .infinity) }
                        .buttonStyle(AccentButtonStyle())
                } else {
                    Button { model.finishQuickSetup(install: true) } label: { Text("Simpan & Siapkan Engine").frame(maxWidth: .infinity) }
                        .buttonStyle(AccentButtonStyle())
                    Button { model.finishQuickSetup(install: false) } label: { Text("Simpan & Lewati Dulu").frame(maxWidth: .infinity) }
                        .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }
}

/// One click: writes the Finder workflow and opens System Settings > Extensions > Finder, where the user only has to tick it.
struct QuickActionButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text("Klik kanan foto atau video di Finder › Quick Actions › \(QuickAction.name).").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button(model.quickActionInstalled ? "Pasang Ulang Quick Action Finder" : "Pasang Quick Action Finder") { model.installQuickAction() }.controlSize(.small)
        if let n = model.quickActionNote { Text(n).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
    }
}

struct OutputFolderPicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text("Lokasi simpan output").font(.caption)
        Picker("", selection: Binding(get: { model.settings.outputFolder != nil },
                                      set: { custom in
                                          if !custom { model.settings.outputFolder = nil } else if model.settings.outputFolder == nil { model.chooseOutputFolder() }
                                      })) {
            Text("Folder yang sama").tag(false)
            Text("Folder khusus").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden()
        if let f = model.settings.outputFolder {
            HStack {
                Text(f.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Button("Ganti…", action: model.chooseOutputFolder).controlSize(.small)
            }
        } else {
            Text("Hasil disimpan di samping file sumber.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Where the disk goes, and the two ways to get it back.
struct StorageSection: View {
    @ObservedObject var model: AppModel
    var heading = true  // the Control Center puts it in a titled card instead

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if heading { Text("Penyimpanan").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            if let u = model.usage {
                Text("PutaranFile memakai \(gb(u.total))" + (u.bundled > 0 ? " di folder data, dan \(gb(u.bundled)) di dalam app" : "")).font(.callout)
                ForEach([("Konverter file (filee)", u.filee), ("AI Hapus Latar Foto (BiRefNet)", u.photoModel + u.engine), ("AI Hapus Latar Video (MatAnyone · PyTorch)", u.video)], id: \.0) { r in
                    HStack { Text(r.0); Spacer(); Text(gb(r.1)).foregroundStyle(.secondary) }.font(.caption)
                }
                if !model.duplicates.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Salinan ganda: \(model.duplicates.map(\.title).joined(separator: ", ")) · ±\(gb(model.duplicates.map(\.bytes).reduce(0, +)))").font(.caption).fixedSize(horizontal: false, vertical: true)
                        Text("Versi lama meninggalkan salinan yang kini sudah ada di dalam app. App memakai yang di dalam app.").font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Bersihkan Salinan Ganda") { model.cleanDuplicates() }.controlSize(.small)
                    }
                }
                HStack {
                    Button("Hapus AI Video") { model.remove(DeleteCopy.aiVideo(bytes: u.video, size: gb)) { try Storage.removeVideo() } }.disabled(u.video == 0)
                    Button("Hapus Semua AI") { model.remove(DeleteCopy.allAI(bytes: u.photoModel + u.engine + u.video, size: gb)) { try Storage.removeAI() } }.disabled(u.engine + u.video + u.photoModel == 0)
                }.controlSize(.small)
            } else {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Menghitung…").font(.caption).foregroundStyle(.secondary) }
            }
            if let n = model.storageNote { Text(n).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Button("Buka Pengaturan Awal…") { model.showQuickSetup = true }.controlSize(.small)
        }
        .onAppear { model.refreshUsage() }
    }
}

struct MainTab: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var setup: EngineSetup
    var recentRows = 4  // the Control Center has room for more

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !setup.status.ready || setup.isRunning { SetupBanner(setup: setup, compact: true) { model.openControlCenter() } }
            if !model.duplicates.isEmpty {  // after an upgrade: offered once, never done behind the user's back
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "externaldrive.badge.minus").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ada salinan ganda dari versi lama (±\(gb(model.duplicates.map(\.bytes).reduce(0, +))))").font(.callout)
                        Text("App sudah membawa file yang sama; yang di folder data tidak terpakai lagi.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Bersihkan") { model.cleanDuplicates() }.controlSize(.small)
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.10)))
            }
            DropZone(model: model)
            if !model.pending.isEmpty { Chips(model: model) }
            if let n = model.notice { Text(n).font(.caption).foregroundStyle(.orange) }

            if !jobs.jobs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    let running = jobs.jobs.filter { $0.state == .running }.count
                    Text(running > 0 ? "Berjalan · \(running) aktif, \(jobs.jobs.count - running) antre" : "Antrean")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(jobs.jobs) { j in JobRow(job: j) { jobs.cancel(j.id) } }
                }
            }

            if !jobs.recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Terakhir").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    // explicit height (ScrollView has none of its own): 4 whole rows, more scroll
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) { ForEach(jobs.recent) { RecentRow(item: $0) } }
                    }
                    .frame(height: CGFloat(min(jobs.recent.count, recentRows)) * (recentRowHeight + 4))
                }
            }
        }
    }
}

private struct SettingsTab: View {
    @ObservedObject var model: AppModel

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Ketajaman Potongan (Remove BG)") {
                Picker("", selection: $model.settings.edge) {
                    ForEach(EdgeMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(model.settings.edge.hint).font(.caption).foregroundStyle(.secondary)
            }
            section("Format Video Remove BG") {
                Picker("", selection: $model.settings.video) {
                    ForEach(VideoPreset.offered, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Text(model.settings.video.hint).font(.caption).foregroundStyle(.secondary)
            }
            section("Ukuran Video (Kompres & Konversi)") {
                Picker("", selection: $model.settings.videoResolution) { ForEach(VideoResolution.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.menu).labelsHidden().frame(maxWidth: 220, alignment: .leading)
                Text(model.settings.videoResolution.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(VideoSizeScope.text).font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            section("Tingkat Kompresi (Kompres)") {
                Picker("", selection: $model.settings.compress) {
                    ForEach(CompressLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(model.settings.compress.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Foto, video, dan audio mengikuti tingkat ini. PDF punya satu mode saja. PNG: Ringan tanpa kehilangan piksel, lainnya mengurangi jumlah warna.")
                    .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            section("Lokasi Output") { OutputFolderPicker(model: model) }
            section("Finder") { QuickActionButton(model: model) }
            Divider()
            StorageSection(model: model)
            Text("Seret tetap satu langkah: pengaturan ini hanya menentukan nilai bawaan di baliknya.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct PopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.showQuickSetup, model.packStep == nil {
                Picker("", selection: $model.tab) {
                    ForEach(AppModel.Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }

            if let step = model.packStep { PackChangeCard(step: step, busy: model.packBusy, send: model.packEvent) }  // the question replaces the page: the popover is small
            else if model.showQuickSetup { QuickSetupView(model: model) }
            else if model.tab == .main { MainTab(model: model, jobs: jobs, setup: model.engine) } else { SettingsTab(model: model) }

            Divider()
            HStack(alignment: .center) {
                if model.trusted {
                    Text(model.settings.openWays.first.map { "Buka Donut: \($0)." } ?? "Donut dimatikan di Pintasan & Gestur.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Izin Accessibility membuat tombol Flip dan Esc bekerja juga saat kursor di luar Donut.").font(.caption).foregroundStyle(.secondary)
                        Button("Buka Pengaturan Sistem", action: model.askAccessibility).controlSize(.small)
                    }
                }
                Spacer(minLength: 8)
                Button("Keluar") { NSApp.terminate(nil) }.controlSize(.small).keyboardShortcut("q")
            }
            Button { model.openControlCenter() } label: { Label("Buka Pengaturan Lengkap…", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity) }
                .controlSize(.regular)
        }
        .padding(16)
        .frame(width: 340)
        .tint(model.settings.accent.color)
    }
}
