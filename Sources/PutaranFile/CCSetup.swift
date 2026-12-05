import AppKit
import DonutCore
import SwiftUI

// What the user sees while the app gets ready, and when a smaller engine pack asks before it touches the AI files.

/// The buttons and progress of `Setup`: one primary action in the accent colour, the rest quiet. Used by the banner and by the Engine page.
struct SetupControls: View {
    @ObservedObject var setup: EngineSetup

    var body: some View {
        switch setup.phase {
        case .running(let p, let label):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: p)
                HStack {
                    Text("\(label) · \(Int(p * 100))%").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Batal") { setup.cancel() }.buttonStyle(QuietButtonStyle(compact: true))
                }
            }
        case .failed(let why):
            VStack(alignment: .leading, spacing: 8) {
                Text(why).font(.system(size: 11.5)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Button("Coba Lagi") { setup.start(profile: setup.profile) }.buttonStyle(AccentButtonStyle(compact: true)).disabled(!setup.status.canPrepare)
            }
        case .cancelled:
            VStack(alignment: .leading, spacing: 8) {
                Text("Dibatalkan. Unduhan yang sudah masuk dilanjutkan saat kamu mencoba lagi.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Siapkan Engine") { setup.start(profile: setup.profile) }.buttonStyle(AccentButtonStyle(compact: true)).disabled(!setup.status.canPrepare)
            }
        case .idle:
            Button("Siapkan Engine") { setup.start(profile: setup.profile) }.buttonStyle(AccentButtonStyle(compact: true)).disabled(!setup.status.canPrepare)
        }
    }
}

/// A command the user has to run in Terminal (ffmpeg, Python): shown with a copy button, never run by the app.
private struct TerminalFix: View {
    let command: String
    var body: some View {
        HStack(spacing: 6) {
            Text(command).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Button("Salin") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(command, forType: .string) }
                .buttonStyle(QuietButtonStyle(compact: true)).controlSize(.small).help(command)
        }
    }
}

/// "Siapkan PutaranFile": a short banner on Beranda (and in the menu bar popover). It never covers a page and never blocks the sidebar; it names only what
/// is missing, has ONE primary button, and is gone the moment everything is in place (its caller shows it only while something is missing or running).
struct SetupBanner: View {
    @ObservedObject var setup: EngineSetup
    var compact = false  // the popover: the button goes under the text
    var detail: (() -> Void)?  // opens Engine & Tentang

    private var missing: [EngineRow] { setup.rows.filter(\.isMissing) }

    private var summary: String {
        var s = "Belum terpasang: " + missing.map(\.shortTitle).joined(separator: ", ")
        if case .idle = setup.phase, setup.status.canPrepare { let b = Setup.downloadBytes(profile: setup.profile); if b > 0 { s += " · unduh ±\(gb(b))" } }
        return s
    }

    var body: some View {
        let busy = setup.isRunning
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: busy ? "arrow.down.circle" : "shippingbox").font(.system(size: 19, weight: .regular)).foregroundStyle(.tint).frame(width: 24).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Siapkan PutaranFile").font(.system(size: 13.5, weight: .semibold))
                    Text(busy ? "Sedang memasang. Kamu tetap bisa memakai aplikasi." : summary).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if !compact, setup.phase == .idle { HStack(spacing: 8) { actions } }
            }
            ForEach(missing.filter { $0.fix != nil }) { i in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(i.shortTitle) dipasang lewat Terminal:").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    if let f = i.fix { TerminalFix(command: f) }
                }.padding(.leading, 36)
            }
            if compact || setup.phase != .idle {
                SetupControls(setup: setup).padding(.leading, 36)
                if compact, !busy, let detail { Button("Lihat Detail", action: detail).buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(.tint).padding(.leading, 36) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CC.card.fill(.tint.opacity(0.09)))
        .overlay(CC.card.strokeBorder(.tint.opacity(0.32), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var actions: some View {
        if let detail { Button("Detail", action: detail).buttonStyle(QuietButtonStyle(compact: true)) }
        SetupControls(setup: setup)
    }
}

/// Engine & Tentang: what the app needs, by what each thing does, and the action when something is missing. The same five rows are always listed (the ones the
/// chosen pack does not use say "Di luar paket ini", in grey) and the action line has a fixed slot: moving between packs changes words, never the height.
struct ModuleStatusCard: View {
    @ObservedObject var setup: EngineSetup

    var body: some View {
        CCCard(title: "Status engine") {
            ForEach(setup.rows) { r in
                let outside = r.state == .outside
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: outside ? "minus.circle" : r.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(outside ? AnyShapeStyle(.tertiary) : AnyShapeStyle(r.ok ? Color.green : Color.orange)).frame(width: 16)
                        Text(r.title).font(.system(size: 13)).foregroundStyle(outside ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(r.detail(size: gb)).font(.system(size: 11.5)).foregroundStyle(outside ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                            .multilineTextAlignment(.trailing).lineLimit(1).truncationMode(.middle)
                    }
                    if let f = r.fix { TerminalFix(command: f).padding(.leading, 24) }
                }
            }
            Divider()
            Group {
                if !setup.status.ready || setup.isRunning { SetupControls(setup: setup) }
                else { Label("Semua yang dibutuhkan paket ini sudah siap.", systemImage: "checkmark").font(.system(size: 11.5)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)  // the progress state needs two lines; the others keep the same height
        }
    }
}

// MARK: moving to a smaller pack

/// The dim layer and the question card, over the whole Control Center window; it swallows clicks, Esc and "Batal" leave it. It exists in the view tree ONLY
/// while a question is on screen (`if let step` at the call site): an overlay that is always there, even an empty one, took the clicks of the AppKit page views
/// beneath it (controls on every page stopped responding).
struct PackChangeOverlay: View {
    let step: PackChange.Step
    let busy: Bool
    let send: (PackChange.Event) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).contentShape(Rectangle()).onTapGesture {}
            PackChangeCard(step: step, busy: busy, send: send).padding(22)
        }
    }
}

/// Tahap 1: keep the files, delete them, or cancel. Tahap 2: the real, permanent question with the exact size.
struct PackChangeCard: View {
    let step: PackChange.Step
    let busy: Bool
    let send: (PackChange.Event) -> Void

    private var final: Bool { if case .confirmDelete = step { true } else { false } }

    var body: some View {
        let plan = step.plan
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: final ? "trash.circle.fill" : "externaldrive.badge.checkmark").font(.system(size: 26)).foregroundStyle(final ? AnyShapeStyle(Color(red: 0.86, green: 0.25, blue: 0.25)) : AnyShapeStyle(.tint))
                VStack(alignment: .leading, spacing: 3) {
                    Text(final ? DeleteCopy.deleteTitle(plan, size: gb) : DeleteCopy.moveTitle(plan)).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(final ? DeleteCopy.deleteSubtitle : DeleteCopy.moveBody)
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(plan.components.enumerated()), id: \.element.id) { i, c in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: c.kind == .video ? "film" : "photo").frame(width: 18).foregroundStyle(.secondary)
                        Text(c.title).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text("±\(gb(c.bytes))").font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    if i < plan.components.count - 1 { Divider().padding(.horizontal, 12) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))

            if final {
                Text(DeleteCopy.deleteBody(plan, size: gb))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    Button { send(.confirmDelete) } label: { Text(busy ? DeleteCopy.deletingButton : DeleteCopy.confirmButton).frame(maxWidth: .infinity) }
                        .buttonStyle(DangerButtonStyle()).disabled(busy)
                    Button { send(.cancel) } label: { Text(DeleteCopy.cancelButton).frame(maxWidth: .infinity) }
                        .buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).disabled(busy)
                }
            } else {
                VStack(spacing: 8) {
                    Button { send(.keep) } label: { Text(DeleteCopy.keepButton).frame(maxWidth: .infinity) }
                        .buttonStyle(AccentButtonStyle()).keyboardShortcut(.defaultAction)
                    Text(DeleteCopy.keepHint)
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                    Button { send(.askDelete) } label: { Text(DeleteCopy.askDeleteButton).frame(maxWidth: .infinity) }
                        .buttonStyle(QuietButtonStyle())
                    Button { send(.cancel) } label: { Text(DeleteCopy.cancelButton).frame(maxWidth: .infinity) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).font(.system(size: 12.5)).padding(.top, 2).keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 28, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(final ? "Konfirmasi hapus file AI" : "Pindah paket")
    }
}
