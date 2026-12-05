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
                CCChoice(options: CompressLevel.allCases, selection: model.settings.compress, title: \.title, pick: { model.settings.compress = $0 }, minWidth: 110)
                CCNote(model.settings.compress.hint)
                Divider()
                Text("Ketajaman potongan (Remove BG)").font(.system(size: 12))
                CCChoice(options: EdgeMode.allCases, selection: model.settings.edge, title: \.title, pick: { model.settings.edge = $0 }, minWidth: 110)
                CCNote(model.settings.edge.hint)
            }
            CCCard(title: "Video") { VideoSettings(model: model) }
            CCCard(title: "Finder") { QuickActionButton(model: model) }
        }
        .onChange(of: active) { _, now in if now { model.syncLaunchAtLogin() } }
        .onAppear { model.syncLaunchAtLogin() }
    }
}

/// Ukuran video (Kompres and the video conversions) and the Remove BG video format: the two things that decide what a finished video looks like.
struct VideoSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let r = model.settings.videoResolution
        HStack(alignment: .firstTextBaseline) {
            Text("Ukuran video").font(.system(size: 12))
            Spacer()
            Text(r.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(r == .asli ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
        }
        CCChoice(options: VideoResolution.allCases, selection: r, title: \.shortTitle, pick: { model.settings.videoResolution = $0 }, minWidth: 72)
        CCNote(r.hint)
        if r != .asli {
            let l = r.outputSize(width: 1920, height: 1080), v = r.outputSize(width: 1080, height: 1920)
            CCNote("Contoh: 1920×1080 → \(l.width)×\(l.height) · vertikal 1080×1920 → \(v.width)×\(v.height). Rasio tetap, tidak pernah diperbesar.")
        }
        Text(VideoSizeScope.text).font(.system(size: 11)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        Divider()
        Text("Format video Remove BG").font(.system(size: 12))
        CCChoice(options: VideoPreset.offered, selection: model.settings.video, title: \.shortTitle, pick: { model.settings.video = $0 }, minWidth: 130)
        CCNote(model.settings.video.hint)
    }
}

enum VideoSizeScope {
    static let text = "Berlaku untuk Kompres video dan konversi video ke MP4, MOV, MKV, dan WebM. GIF, audio, dan Remove BG Video tidak ikut: hasilnya tetap berukuran asli."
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
                    CCNote("Berlaku untuk jendela, menu bar, dan Donut.")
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
                CCChoice(options: DeviceMode.allCases, selection: model.settings.device, title: \.title, pick: { model.settings.device = $0 }, minWidth: 160)
            }
            CCCard(title: "Paket engine") { ProfileChoice(model: model, noteLines: 1) }
            ModuleStatusCard(setup: setup)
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
