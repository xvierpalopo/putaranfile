import AppKit
import DonutCore
import SwiftUI

/// Records the next key combination while the Control Center is the active window. The registered shortcut is released first (`shortcutRecording`),
/// otherwise pressing the old combination would trigger it instead of being captured. The monitor lives only while recording.
@MainActor
final class ShortcutRecorder: ObservableObject {
    @Published var recording = false
    @Published var hint: String?
    private var monitor: Any?

    func start(_ model: AppModel) {
        stop(model)
        recording = true; hint = nil; model.shortcutRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak model] e in
            guard let self, let model else { return e }
            MainActor.assumeIsolated { self.handle(e, model) }
            return nil  // swallowed: no beep for a combination nobody asked to type
        }
    }

    func stop(_ model: AppModel) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { recording = false }
        if model.shortcutRecording { model.shortcutRecording = false }
    }

    private func handle(_ e: NSEvent, _ model: AppModel) {
        guard recording else { return }
        if e.keyCode == Gesture.escape { stop(model); return }
        let mods = DragTrigger.keys(e.modifierFlags)
        guard let sc = Shortcut.from(mods: mods, keyCode: e.keyCode) else { hint = Shortcut.rejection(mods: mods, keyCode: e.keyCode); return }
        hint = nil
        model.settings.globalShortcut = sc  // while `shortcutRecording` is still set, so nothing registers the half-way state
        stop(model)
    }
}

/// Pintasan & Gestur: how the Donut is opened (modifier, mouse button, Hold-to-Open, drag distance, a global shortcut) and how it is turned.
/// Every control edits `AppSettings`; `DragTrigger` and `GlobalHotkey` read them at every event, so a change applies to the very next drag.
struct ShortcutsPage: View {
    @ObservedObject var model: AppModel
    let active: Bool
    @StateObject private var rec = ShortcutRecorder()
    @State private var systemWarning: String?

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 14) {
            dragCard(s)
            holdCard(s)
            distanceCard(s)
            shortcutCard(s)
            flipCard(s)
            permissionsCard()
        }
        .onChange(of: active) { _, on in
            if on { refreshPermissions() } else { rec.stop(model) }
        }
        .onChange(of: s.globalShortcut) { _, _ in refreshWarning() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in rec.stop(model) }
        .onAppear { refreshPermissions(); refreshWarning() }
        .onDisappear { rec.stop(model) }
    }

    private func refreshPermissions() { model.trusted = AXIsProcessTrusted(); model.refreshFinderAccess() }
    private func refreshWarning() { systemWarning = SystemShortcuts.conflict(for: model.settings.globalShortcut) }

    // MARK: 1. the drag itself

    private func dragCard(_ s: AppSettings) -> some View {
        let on = s.dragTriggerEnabled
        return CCCard(title: "Membuka Donut saat menyeret") {
            CCSwitch(title: "Donut muncul saat menyeret file", hint: "Mati = tidak ada seretan yang membuka Donut. Pintasan keyboard di bawah tetap bisa.", isOn: $model.settings.dragTriggerEnabled)
            VStack(alignment: .leading, spacing: 8) {
                Text("Tombol pendamping (tahan sambil menyeret)").font(.system(size: 12)).padding(.top, 6)
                CCChoice(options: DragModifier.allCases, selection: s.dragModifier, title: \.title, pick: setModifier, minWidth: 124)
                if !s.modifierWorks {
                    CCNote("Tanpa tombol pendamping dengan klik kiri akan membuka Donut di setiap seretan file, jadi hanya mode \"Tahan untuk membuka\" yang aktif. Pakai klik tengah atau kanan untuk membuka tanpa tombol.", warn: true)
                } else if let n = s.dragModifier.note {
                    CCNote(n, warn: true)
                } else {
                    CCNote("Bentrok dengan pintasan lain? Pilih kombinasi lain, atau pakai klik tengah / kanan.")
                }
                Text("Tombol mouse untuk menyeret").font(.system(size: 12)).padding(.top, 6)
                CCChoice(options: DragButton.allCases, selection: s.dragButton, title: \.title, pick: setButton, minWidth: 110)
                CCNote(s.dragButton.hint)
                if s.dragButton != .left, model.finderAccess != .granted {
                    CCNote("Gestur ini membaca file terpilih di Finder, jadi butuh izin Otomasi Finder (lihat \"Izin macOS\" di bawah).", warn: true)
                }
            }
            .disabled(!on).opacity(on ? 1 : 0.45)
        }
    }

    private func setModifier(_ m: DragModifier) {
        model.settings.dragModifier = m
        if m == .none, model.settings.dragButton == .left { model.settings.holdToOpenEnabled = true }  // no key and the left button would be every drag: Hold-to-Open takes over
    }

    private func setButton(_ b: DragButton) {
        model.settings.dragButton = b
        if b == .left, model.settings.dragModifier == .none { model.settings.holdToOpenEnabled = true }
    }

    // MARK: 2. Hold-to-Open, 3. drag distance

    private func holdCard(_ s: AppSettings) -> some View {
        let on = s.dragTriggerEnabled
        return CCCard(title: "Tahan untuk membuka (Hold-to-Open)") {
            CCSwitch(title: "Buka otomatis saat seretan ditahan diam",
                     hint: "Mulai menyeret file lalu tahan kursor diam sebentar: Donut terbuka sendiri, tanpa menekan tombol apa pun.",
                     isOn: $model.settings.holdToOpenEnabled, disabled: !on)
            CCStepSlider(title: "Lama menahan", unit: "ms", range: AppSettings.holdRange, step: 50, value: s.holdToOpenMs,
                         hint: "Makin pendek makin cepat terbuka, tapi jeda alami saat menyeret ikut memicunya.") { model.settings.holdToOpenMs = $0 }
                .disabled(!on || !s.holdToOpenEnabled).opacity(on && s.holdToOpenEnabled ? 1 : 0.45)
        }
    }

    private func distanceCard(_ s: AppSettings) -> some View {
        CCCard(title: "Sensitivitas jarak seret") {
            CCStepSlider(title: "Jarak minimum sebelum dianggap menyeret", unit: "px", range: AppSettings.distanceRange, step: 4, value: s.dragDistance,
                         hint: "Klik biasa yang bergeser sedikit tidak akan memicu Donut. Naikkan bila sering salah picu.") { model.settings.dragDistance = $0 }
                .disabled(!s.dragTriggerEnabled).opacity(s.dragTriggerEnabled ? 1 : 0.45)
        }
    }

    // MARK: 4. the global shortcut

    private func shortcutCard(_ s: AppSettings) -> some View {
        let on = s.globalShortcutEnabled
        let warning = model.shortcutNote ?? systemWarning ?? s.globalShortcut.knownConflict
        return CCCard(title: "Pintasan keyboard global") {
            CCSwitch(title: "Buka Donut dengan pintasan",
                     hint: "Pilih file di Finder (atau Desktop), tekan pintasan: Donut muncul di kursor tanpa menyeret apa pun. Klik irisan untuk memilih; Esc, klik di luar, atau pintasan yang sama menutupnya.",
                     isOn: $model.settings.globalShortcutEnabled)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if rec.recording {
                        Text("Tekan kombinasi tombol…  (Esc untuk batal)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.tint)
                    } else {
                        ForEach(Array(s.globalShortcut.parts.enumerated()), id: \.offset) { _, p in KeyCap(text: p) }
                    }
                    Spacer(minLength: 8)
                    Button(rec.recording ? "Batal" : "Rekam Ulang") { if rec.recording { rec.stop(model) } else { rec.start(model) } }
                    Button("Bawaan") { model.settings.globalShortcut = .default }.disabled(rec.recording || s.globalShortcut == .default)
                }.controlSize(.small)
                if let h = rec.hint { CCNote(h, warn: true) }
                else if let w = warning { CCNote(w, warn: true) }
                else if on { CCNote("Pintasan terdaftar.") }
                if let n = model.finderNote { CCNote(n, warn: true) }
            }
            .disabled(!on).opacity(on ? 1 : 0.45)
        }
    }

    // MARK: 5. turning the Donut

    private func flipCard(_ s: AppSettings) -> some View {
        CCCard(title: "Membalik Sisi A ↔ B") {
            Text("Tombol untuk membalik sisi").font(.system(size: 12))
            CCChoice(options: FlipKey.allCases, selection: s.flipKey, title: \.title, pick: { model.settings.flipKey = $0 }, minWidth: 150)
            if s.flipKey == .none {
                CCNote("Tab tidak pernah ditangkap, jadi Option+Tab dan pengganti app lain tetap berjalan normal. Balik sisi lewat scroll.")
            }
            Divider()
            CCSwitch(title: "Scroll untuk membalik sisi", hint: s.flipKey == .none ? "Terkunci menyala: tanpa tombol flip, scroll satu-satunya cara." : "Roda mouse atau dua jari di trackpad.",
                     isOn: Binding(get: { s.wheelFlips }, set: { model.settings.scrollToFlipEnabled = $0 }), disabled: s.flipKey == .none)
            Divider()
            Text("Sisi saat Donut pertama muncul").font(.system(size: 12))
            CCChoice(options: [Side.a, Side.b], selection: s.startSide, title: \.title, pick: { model.settings.startSide = $0 }, minWidth: 110)
            CCNote("Sisi A berisi aksi utama dan format yang sering dipakai; Sisi B berisi format lainnya.")
        }
    }

    // MARK: permissions

    private func permissionsCard() -> some View {
        CCCard(title: "Izin macOS") {
            permission(ok: model.trusted, title: "Accessibility",
                       detail: "Tanpa ini Donut tetap muncul, tetapi tombol flip dan Esc hanya bekerja saat kursor berada di atas Donut.",
                       action: "Buka Izin Accessibility", run: model.askAccessibility)
            Divider()
            permission(ok: model.finderAccess == .granted, title: "Otomasi Finder",
                       detail: "Hanya untuk klik tengah/kanan dan pintasan global: membaca file yang terpilih di Finder. Tidak mengubah apa pun.",
                       action: model.finderAccess == .denied ? "Buka Pengaturan Otomasi" : "Izinkan…",
                       run: {
                           if model.finderAccess == .denied { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) } else { model.requestFinderAccess() }
                       })
            HStack { Button("Cek Lagi", action: refreshPermissions) }.controlSize(.small)
        }
    }

    private func permission(ok: Bool, title: String, detail: String, action: String, run: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(ok ? .green : .orange).font(.system(size: 15)).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) · \(ok ? "Diizinkan" : "Belum diizinkan")").font(.system(size: 13))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !ok { Button(action, action: run).controlSize(.small) }
        }
    }
}
