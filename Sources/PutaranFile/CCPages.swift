import AppKit
import DonutCore
import SwiftUI

// MARK: Umum

struct GeneralPage: View {
    @ObservedObject var model: AppModel
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CCCard(title: "Saat aplikasi mulai") {
                CCSwitch(title: "Jalankan saat login (mode senyap di background)",
                         hint: "Hanya ikon di Menu Bar, tanpa jendela. Seret-ke-Donut langsung aktif dan diam saat idle.",
                         isOn: Binding(get: { model.settings.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if let n = model.loginNote { CCNote(n, warn: true) }
                Divider()
                CCSwitch(title: "Buka jendela ini saat aplikasi dibuka manual", hint: "Dibuka dari Launchpad, Spotlight, atau Finder. Saat login tidak pernah membuka jendela.",
                         isOn: $model.settings.openWindowOnManualLaunch)
                Divider()
                CCSwitch(title: "Tampilkan di Dock", hint: "Tanpa ini, ikon Dock hanya ada selama jendela terbuka.", isOn: $model.settings.showInDock)
                Divider()
                CCSwitch(title: "Saat jendela ditutup, tetap jalan di background",
                         hint: "Menutup jendela hanya menyembunyikannya; Donut tetap aktif. Matikan kalau mau menutup berarti keluar.",
                         isOn: $model.settings.closeWindowToTray)
            }
            CCCard(title: "Hasil") {
                OutputFolderPicker(model: model)
                Divider()
                Text("Tingkat kompresi").font(.system(size: 12))
                Picker("", selection: $model.settings.compress) { ForEach(CompressLevel.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                CCNote(model.settings.compress.hint)
                Divider()
                Text("Format video Remove BG").font(.system(size: 12))
                Picker("", selection: $model.settings.video) { ForEach(VideoPreset.offered, id: \.self) { Text($0.shortTitle).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                CCNote(model.settings.video.hint)
                Divider()
                Text("Ketajaman potongan").font(.system(size: 12))
                Picker("", selection: $model.settings.edge) { ForEach(EdgeMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                CCNote(model.settings.edge.hint)
            }
            CCCard(title: "Finder") { QuickActionButton(model: model) }
        }
        .onChange(of: active) { _, now in if now { model.syncLaunchAtLogin() } }
        .onAppear { model.syncLaunchAtLogin() }
    }
}

// MARK: Tampilan

struct ThemePage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let s = model.settings
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                CCCard(title: "Mode tampilan") {
                    CCChoice(options: AppearanceMode.allCases, selection: s.appearance, title: \.title, pick: { model.settings.appearance = $0 }, minWidth: 90)
                    CCNote("Berlaku untuk jendela, Popover, dan Donut.")
                }
                CCCard(title: "Kejernihan kaca Donut") {
                    CCChoice(options: GlassClarity.allCases, selection: s.glassClarity, title: \.title, pick: { model.settings.glassClarity = $0 }, minWidth: 150)
                    CCNote(s.glassClarity.hint)
                }
                CCCard(title: "Warna aksen") {
                    HStack(spacing: 14) {
                        ForEach(AccentChoice.allCases, id: \.self) { a in
                            Button { model.settings.accent = a } label: {
                                VStack(spacing: 4) {
                                    Circle().fill(a.color).frame(width: 28, height: 28)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(s.accent == a ? 0.9 : 0.15), lineWidth: s.accent == a ? 2.5 : 1).padding(-4))
                                    Text(a.title).font(.system(size: 10.5)).lineLimit(1).fixedSize().foregroundStyle(s.accent == a ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain).help(a.title)
                            .accessibilityLabel(a.title).accessibilityAddTraits(s.accent == a ? .isSelected : [])
                        }
                    }.padding(.vertical, 4)
                    HStack(spacing: 12) {
                        Button("Contoh Tombol") {}.buttonStyle(AccentButtonStyle(compact: true))
                        Toggle("", isOn: .constant(true)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        ProgressView(value: 0.6).frame(width: 70)
                    }
                }
            }.frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                LiveDonut(settings: s, category: .foto, side: .a, interactive: true)
                Text("Pratinjau langsung").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Engine & Tentang

struct EnginesPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var setup: EngineSetup

    init(model: AppModel) { self.model = model; setup = model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CCCard(title: "Perangkat dan akselerasi") {
                Label(model.hardware.name, systemImage: "cpu").font(.system(size: 13, weight: .semibold))
                ForEach(model.hardware.lines(mode: model.settings.device), id: \.self) { Text($0).font(.system(size: 11.5)).foregroundStyle(.secondary) }
                Picker("", selection: $model.settings.device) { ForEach(DeviceMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            CCCard(title: "Paket engine") { ProfileChoice(model: model) }
            if !setup.status.ready || setup.isRunning {
                SetupCard(setup: setup)
            } else {
                CCCard(title: "Status modul") {
                    ForEach(setup.status.items) { i in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 16)
                            Text(i.title).font(.system(size: 13))
                            Spacer()
                            Text(i.detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            CCCard(title: "Penyimpanan") { StorageSection(model: model, heading: false) }
            about
        }
    }

    private var about: some View {
        CCCard(title: "Tentang") {
            HStack(alignment: .center, spacing: 14) {
                LogoView(size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PutaranFile").font(.system(size: 16, weight: .semibold))
                    Text("Versi \(AppInfo.version) · Seret, lepas, beres.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }
            Text("Donut di kursor untuk konversi, kompres, dan Remove BG. Semuanya jalan offline di komputermu.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Buka GitHub") { NSWorkspace.shared.open(AppInfo.repo) }
                Button("Salin Versi") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("PutaranFile v\(AppInfo.version)", forType: .string) }
            }.controlSize(.small)
            Divider()
            Text("Lisensi").font(.system(size: 12, weight: .semibold))
            Text("Kode PutaranFile: MIT. Remove BG foto (BiRefNet, pymatting) dan filee: MIT. Remove BG video memakai MatAnyone, S-Lab License 1.0: hanya untuk pemakaian non-komersial.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
