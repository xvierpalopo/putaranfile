import AppKit
import DonutCore
import SwiftUI

enum CCTab: String, CaseIterable, Identifiable {
    case home, general, shortcuts, donut, theme, engines
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Beranda"; case .general: "Umum"; case .shortcuts: "Pintasan & Gestur"; case .donut: "Lingkaran Donut"
        case .theme: "Tampilan"; case .engines: "Engine & Tentang"
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"; case .general: "gearshape"; case .shortcuts: "keyboard"; case .donut: "circle.circle"; case .theme: "paintpalette"; case .engines: "cpu"
        }
    }
}

/// The desktop window: a plain sidebar and six pages. Everything on them edits `model.settings` (saved on every change) or reuses the
/// Popover's own pieces, so the two never disagree.
struct ControlCenterView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @State private var tab: CCTab

    init(model: AppModel, jobs: JobCenter, tab: CCTab = .home) {
        self.model = model; self.jobs = jobs; _tab = State(initialValue: tab)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                if model.showQuickSetup {
                    QuickSetupView(model: model).frame(width: 400).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(tab.title).font(.title2.weight(.semibold))
                            page
                        }
                        .padding(.horizontal, 28).padding(.top, 44).padding(.bottom, 28)
                        .frame(maxWidth: tab == .donut || tab == .theme ? 820 : 660, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .tint(model.settings.accent.color)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "circle.circle").font(.system(size: 20, weight: .medium)).foregroundStyle(.tint)
                Text("PutaranFile").font(.headline)
            }
            .padding(.leading, 8).padding(.top, 34).padding(.bottom, 16)
            ForEach(CCTab.allCases) { t in
                Button { tab = t } label: {
                    Label(t.title, systemImage: t.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7).padding(.horizontal, 10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(tab == t ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear)))
                        .foregroundStyle(tab == t ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
            Spacer()
            Text("v\(AppInfo.version)").font(.caption).foregroundStyle(.tertiary).padding(.leading, 10)
        }
        .padding(12)
        .frame(width: 210)
        .background(Color.primary.opacity(0.035))
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .home: MainTab(model: model, jobs: jobs, setup: model.engine, recentRows: 8)
        case .general: GeneralPage(model: model)
        case .shortcuts: ShortcutsPage(model: model)
        case .donut: DonutPage(model: model)
        case .theme: ThemePage(model: model)
        case .engines: EnginesPage(model: model)
        }
    }
}

// MARK: shared bits

/// A switch with a title and a one-line explanation.
private struct Switch: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout)
                if let hint { Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).disabled(disabled)
        }
    }
}

/// A row of mutually exclusive choices that wraps onto several lines when it must.
private struct Choice<T: Hashable>: View {
    let options: [T]
    @Binding var selection: T
    let title: (T) -> String
    var minWidth = 118.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(options, id: \.self) { o in
                Button { selection = o } label: {
                    Text(title(o)).font(.callout).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(selection == o ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07))))
                        .foregroundStyle(selection == o ? AnyShapeStyle(AccentChoice.onFill) : AnyShapeStyle(.primary))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
    }
}

// MARK: Umum

private struct GeneralPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            card("Saat aplikasi mulai") {
                Switch(title: "Jalankan saat login (mode senyap di background)",
                       hint: "Hanya ikon di Menu Bar, tanpa jendela. Seret-ke-Donut langsung aktif dan diam saat idle.",
                       isOn: Binding(get: { model.settings.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if let n = model.loginNote { Text(n).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Divider()
                Switch(title: "Buka jendela ini saat aplikasi dibuka manual", hint: "Dibuka dari Launchpad, Spotlight, atau Finder. Saat login tidak pernah membuka jendela.",
                       isOn: $model.settings.openWindowOnManualLaunch)
                Divider()
                Switch(title: "Tampilkan di Dock", hint: "Tanpa ini, ikon Dock hanya ada selama jendela terbuka.", isOn: $model.settings.showInDock)
                Divider()
                Switch(title: "Saat jendela ditutup, tetap jalan di background",
                       hint: "Menutup jendela hanya menyembunyikannya; Donut tetap aktif. Matikan kalau mau menutup berarti keluar.",
                       isOn: $model.settings.closeWindowToTray)
            }
            card("Hasil") {
                OutputFolderPicker(model: model)
                Divider()
                Text("Tingkat kompresi").font(.caption)
                Picker("", selection: $model.settings.compress) { ForEach(CompressLevel.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                Text(model.settings.compress.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                Text("Format video Remove BG").font(.caption)
                Picker("", selection: $model.settings.video) { ForEach(VideoPreset.offered, id: \.self) { Text($0.shortTitle).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                Text(model.settings.video.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                Text("Ketajaman potongan").font(.caption)
                Picker("", selection: $model.settings.edge) { ForEach(EdgeMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                Text(model.settings.edge.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            card("Finder") { QuickActionButton(model: model) }
        }
        .onAppear { model.syncLaunchAtLogin() }
    }
}

// MARK: Pintasan & Gestur

private struct ShortcutsPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 14) {
            card("Memunculkan Donut") {
                Switch(title: "Donut muncul saat menyeret file", hint: "Mati = tidak ada tombol yang membuka Donut. Seret ke ikon Menu Bar atau jendela ini tetap bisa.",
                       isOn: $model.settings.dragTriggerEnabled)
                Text("Tahan tombol ini sambil menyeret").font(.caption).padding(.top, 4)
                Choice(options: DragModifier.allCases, selection: $model.settings.dragModifier, title: \.title, minWidth: 130)
                    .disabled(!s.dragTriggerEnabled).opacity(s.dragTriggerEnabled ? 1 : 0.5)
                Text("Bentrok dengan pintasan lain? Pilih kombinasi, mis. ⌃⌥, atau tombol yang tidak kamu pakai.").font(.caption).foregroundStyle(.secondary)
            }
            card("Membalik Sisi A ↔ B") {
                Text("Tombol saat Donut terbuka").font(.caption)
                Choice(options: FlipKey.allCases, selection: $model.settings.flipKey, title: \.title, minWidth: 150)
                if s.flipKey == .none {
                    Label("Tab tidak pernah ditangkap, jadi Option+Tab tetap mengganti jendela. Balik sisi lewat scroll.", systemImage: "checkmark.shield")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Switch(title: "Scroll untuk membalik sisi", hint: s.flipKey == .none ? "Terkunci menyala: tanpa tombol flip, scroll satu-satunya cara." : "Roda mouse atau dua jari di trackpad.",
                       isOn: $model.settings.scrollToFlipEnabled, disabled: s.flipKey == .none)
            }
            card("Ringkasan") {
                Text(s.dragTriggerEnabled ? "Tahan \(s.dragModifier.title) lalu seret file: Donut muncul di kursor." : "Donut tidak muncul saat menyeret.").font(.callout)
                Text("Balik sisi: \(s.flipWays). Tutup: Esc.").font(.callout).foregroundStyle(.secondary)
            }
            card("Izin Accessibility") {
                HStack(spacing: 8) {
                    Image(systemName: model.trusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(model.trusted ? .green : .orange)
                    Text(model.trusted ? "Diizinkan" : "Belum diizinkan").font(.callout)
                }
                Text("Tanpa izin ini Donut tetap muncul, tetapi tombol flip dan Esc hanya bekerja saat kursor berada di atas Donut.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Buka Izin Accessibility", action: model.askAccessibility)
                    Button("Cek Lagi") { model.trusted = AXIsProcessTrusted() }
                }.controlSize(.small)
            }
        }
        .onAppear { model.trusted = AXIsProcessTrusted() }
    }
}

// MARK: Lingkaran Donut

/// The Donut as the glass would draw it, on a busy backdrop, with the real label view on top. Sectors are SwiftUI shapes (the real glass is Metal).
struct LiveDonut: View {
    let settings: AppSettings
    let category: DonutCategory
    let side: Side
    var base = 0.85
    @StateObject private var m = DonutModel()

    var body: some View {
        let list = m.side == .a ? m.slicesA : m.slicesB
        let r = DonutGeometry.radii(count: list.count)
        let dark = settings.glassClarity == .seimbang
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(colors: [Color(red: 0.22, green: 0.38, blue: 0.74), Color(red: 0.74, green: 0.42, blue: 0.62), Color(red: 0.95, green: 0.72, blue: 0.40)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(alignment: .leading, spacing: 9) {
                ForEach(0..<14, id: \.self) { i in Text("Laporan penjualan kuartal \(i % 4 + 1): sepatu, tas, aksesori — \(1200 + i * 137) unit").font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.55)).lineLimit(1) }
            }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
            ZStack {
                ForEach(list.indices, id: \.self) { i in
                    ZStack {
                        SectorShape(index: i, count: list.count, inner: r.inner, outer: r.outer).fill(.white, style: FillStyle(eoFill: true))
                        if list.count > 1 { SectorShape(index: i, count: list.count, inner: r.inner, outer: r.outer).stroke(.white, style: StrokeStyle(lineWidth: 2 * SliceShape.corner, lineJoin: .round)) }
                    }
                    .compositingGroup().colorMultiply(dark ? Color(white: 0.12) : .white).opacity(dark ? 0.62 : 0.14)
                }
                DonutContent(m: m)
            }
            .frame(width: DonutGeometry.size, height: DonutGeometry.size)
            .scaleEffect(base * settings.donutSize.scale)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: settings.donutSize)
        }
        .frame(width: 340, height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .onAppear(perform: refresh)
        .onChange(of: settings) { _, _ in refresh() }
        .onChange(of: category) { _, _ in refresh() }
        .onChange(of: side) { _, _ in refresh() }
    }

    private func refresh() {
        func face(_ s: Side) -> [Slice] { settings.layout.apply(category.editorSlices(side: s, settings: settings), in: category) }
        m.slicesA = face(.a); m.slicesB = face(.b)
        m.side = side; m.flip = side == .a ? 0 : 1; m.hover = nil
        m.summary = "Pratinjau \(category.title)"; m.ways = settings.flipWays; m.strongHalo = settings.glassClarity == .seimbang
    }
}

/// An annular sector with rounded corners, built like the real one: inset by corner + gap/2, then widened by a round pen (see `SliceShape`).
private struct SectorShape: Shape {
    let index: Int, count: Int, inner: Double, outer: Double

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        if count == 1 {
            p.addEllipse(in: CGRect(x: c.x - outer + 1.5, y: c.y - outer + 1.5, width: 2 * (outer - 1.5), height: 2 * (outer - 1.5)))
            p.addEllipse(in: CGRect(x: c.x - inner - 1.5, y: c.y - inner - 1.5, width: 2 * (inner + 1.5), height: 2 * (inner + 1.5)))
            return p
        }
        let d = SliceShape.corner + SliceShape.gap / 2, r0 = inner + SliceShape.corner, r1 = outer - SliceShape.corner
        let half = Double.pi / Double(count), centre = 2 * Double.pi * Double(index) / Double(count)
        func phi(_ r: Double) -> Double { half - asin(min(d / r, 1)) }
        func pt(_ r: Double, _ a: Double) -> CGPoint { CGPoint(x: c.x + r * sin(centre + a), y: c.y - r * cos(centre + a)) }
        let steps = 18
        p.move(to: pt(r0, -phi(r0)))
        for k in 0...steps { p.addLine(to: pt(r1, -phi(r1) + 2 * phi(r1) * Double(k) / Double(steps))) }
        for k in 0...steps { p.addLine(to: pt(r0, phi(r0) - 2 * phi(r0) * Double(k) / Double(steps))) }
        p.closeSubpath()
        return p
    }
}

private struct DonutPage: View {
    @ObservedObject var model: AppModel
    @State private var category = DonutCategory.foto
    @State private var side = Side.a

    private func rows(_ s: Side) -> [Slice] { model.settings.layout.ordered(category.editorSlices(side: s, settings: model.settings), in: category) }

    var body: some View {
        let s = model.settings, shown = rows(side)
        let visible = shown.filter { !s.layout.isHidden($0.id, in: category) }.count
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Kategori").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(DonutCategory.allCases, id: \.self) { c in
                    Button { category = c } label: {
                        HStack(spacing: 8) {
                            Image(systemName: c.symbol).frame(width: 18)
                            Text(c.title)
                            Spacer(minLength: 0)
                            if s.layout.isCustomized(c) { Circle().fill(.tint).frame(width: 6, height: 6).help("Sudah diubah") }
                        }
                        .padding(.vertical, 6).padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(category == c ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear)))
                        .foregroundStyle(category == c ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.frame(width: 130)

            VStack(spacing: 10) {
                LiveDonut(settings: s, category: category, side: side)
                Picker("", selection: $side) { Text("Sisi A").tag(Side.a); Text("Sisi B").tag(Side.b) }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
                VStack(spacing: 2) {
                    HStack { Text("Ukuran Donut").font(.caption); Spacer(); Text(s.donutSize.title).font(.caption.weight(.semibold)) }
                    Slider(value: Binding(get: { Double(DonutSize.allCases.firstIndex(of: s.donutSize) ?? 1) },
                                          set: { model.settings.donutSize = DonutSize.allCases[min(max(Int($0.rounded()), 0), 2)] }), in: 0...2, step: 1)
                    HStack { Text("Kecil"); Spacer(); Text("Normal"); Spacer(); Text("Besar") }.font(.caption2).foregroundStyle(.tertiary)
                }.frame(width: 300)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Sisi \(side == .a ? "A" : "B") · seret untuk urutan, saklar untuk tampil").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if shown.isEmpty {
                    Text("Tidak ada pilihan di sisi ini.").font(.caption).foregroundStyle(.secondary)
                } else {
                    List {
                        ForEach(shown) { sl in
                            let hidden = s.layout.isHidden(sl.id, in: category)
                            HStack(spacing: 8) {
                                Image(systemName: sl.symbol).frame(width: 18).foregroundStyle(hidden ? .tertiary : .secondary)
                                Text(sl.title).foregroundStyle(hidden ? .tertiary : .primary)
                                Spacer(minLength: 4)
                                Toggle("", isOn: Binding(get: { !hidden }, set: { model.settings.layout.setHidden(sl.id, !$0, in: category) }))
                                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                                    .disabled(!hidden && visible <= 1)  // a face keeps at least one Slice
                            }
                        }
                        .onMove { from, to in
                            var r = shown; r.move(fromOffsets: from, toOffset: to)
                            let other = rows(side == .a ? .b : .a).map(\.id)
                            model.settings.layout.setOrder(side == .a ? r.map(\.id) + other : other + r.map(\.id), in: category)
                        }
                    }
                    .listStyle(.inset)
                    .frame(height: CGFloat(min(shown.count, 9)) * 34 + 12)
                }
                Text("Pratinjau menampilkan semua pilihan; Donut asli melewati format file itu sendiri.").font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Reset Kategori") { model.settings.layout.reset(category) }.disabled(!s.layout.isCustomized(category))
                    Button("Reset Semua ke Default") { model.settings.layout.resetAll() }.disabled(s.layout.isDefault)
                }.controlSize(.small)
            }.frame(minWidth: 230)
        }
    }
}

// MARK: Tampilan

private struct ThemePage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let s = model.settings
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                card("Mode tampilan") {
                    Choice(options: AppearanceMode.allCases, selection: $model.settings.appearance, title: \.title, minWidth: 90)
                    Text("Berlaku untuk jendela, Popover, dan Donut.").font(.caption).foregroundStyle(.secondary)
                }
                card("Kejernihan kaca Donut") {
                    Choice(options: GlassClarity.allCases, selection: $model.settings.glassClarity, title: \.title, minWidth: 150)
                    Text(s.glassClarity.hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                card("Warna aksen") {
                    HStack(spacing: 14) {
                        ForEach(AccentChoice.allCases, id: \.self) { a in
                            Button { model.settings.accent = a } label: {
                                VStack(spacing: 4) {
                                    Circle().fill(a.color).frame(width: 28, height: 28)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(s.accent == a ? 0.9 : 0.15), lineWidth: s.accent == a ? 2.5 : 1).padding(-4))
                                    Text(a == .navy ? "Navy" : a.title).font(.caption2).foregroundStyle(s.accent == a ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain).help(a.title)
                            .accessibilityLabel(a.title).accessibilityAddTraits(s.accent == a ? .isSelected : [])
                        }
                    }.padding(.vertical, 4)
                    HStack(spacing: 10) {
                        Button("Contoh Tombol") {}.buttonStyle(.borderedProminent)
                        Toggle("", isOn: .constant(true)).labelsHidden().toggleStyle(.switch)
                        ProgressView(value: 0.6).frame(width: 70)
                    }.controlSize(.small)
                }
            }.frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                LiveDonut(settings: s, category: .foto, side: .a)
                Text("Pratinjau langsung").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Engine & Tentang

private struct EnginesPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var setup: EngineSetup

    init(model: AppModel) { self.model = model; setup = model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            card("Perangkat dan akselerasi") {
                Label(model.hardware.name, systemImage: "cpu").font(.callout)
                ForEach(model.hardware.lines(mode: model.settings.device), id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                Picker("", selection: $model.settings.device) { ForEach(DeviceMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            card("Paket engine") { ProfileChoice(model: model) }
            if !setup.status.ready || setup.isRunning {
                SetupCard(setup: setup)
            } else {
                card("Status modul") {
                    ForEach(setup.status.items) { i in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 16)
                            Text(i.title).font(.callout)
                            Spacer()
                            Text(i.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            StorageSection(model: model)  // has its own heading
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
            card("Tentang") {
                Text("PutaranFile v\(AppInfo.version)").font(.callout.weight(.semibold))
                Text("Donut di kursor untuk konversi, kompres, dan Remove BG. Semuanya jalan offline di komputermu.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Buka GitHub") { NSWorkspace.shared.open(AppInfo.repo) }
                    Button("Salin Versi") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("PutaranFile v\(AppInfo.version)", forType: .string) }
                }.controlSize(.small)
                Divider()
                Text("Lisensi").font(.caption.weight(.semibold))
                Text("Kode PutaranFile: MIT. Remove BG foto (BiRefNet, pymatting) dan filee: MIT. Remove BG video memakai MatAnyone, S-Lab License 1.0: hanya untuk pemakaian non-komersial.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
