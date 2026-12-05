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
    var hint: String {
        switch self {
        case .home: "Seret file ke sini, atau langsung ke Donut dari Finder."
        case .general: "Saat mulai, lokasi hasil, dan menu klik kanan Finder."
        case .shortcuts: "Tombol dan gestur yang membuka dan memutar Donut."
        case .donut: "Atur isi dan urutan irisan; coba langsung di pratinjau."
        case .theme: "Mode terang atau gelap, warna aksen, dan kejernihan kaca."
        case .engines: "Perangkat, paket engine, penyimpanan, dan info aplikasi."
        }
    }
    var maxWidth: CGFloat { switch self { case .home: 800; case .donut, .theme: 900; default: 720 } }
}

/// The desktop window: a sidebar and six pages. Everything on them edits `model.settings` (saved on every change) or reuses the Popover's own pieces,
/// so the two never disagree.
///
/// Each page is built the first time it is shown (the others one after another while the window is idle, so the first click on a tab is as fast as the tenth)
/// and then kept in a hosting view of its own (`PageStack`): switching is instant (no fade), so spamming the sidebar costs next to nothing and a page keeps
/// its scroll position and its choices. Nothing here animates on a timer: an idle window does no work.
struct ControlCenterView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @State private var tab: CCTab
    @State private var built: Set<CCTab>

    init(model: AppModel, jobs: JobCenter, tab: CCTab = .home) {
        self.model = model; self.jobs = jobs; _tab = State(initialValue: tab); _built = State(initialValue: [tab])
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                sidebar
                Divider()
                stage
            }
            // only while a question is on screen: nothing at all in the tree otherwise (see PackChangeOverlay)
            if let step = model.packStep { PackChangeOverlay(step: step, busy: model.packBusy, send: model.packEvent) }
        }
        .frame(minWidth: 940, minHeight: 600)
        .tint(model.settings.accent.color)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: prebuild)
        .onChange(of: model.homeReset) { _, _ in goHome() }
    }

    /// A window that comes back from the menu bar opens on Beranda, not wherever the last one was closed.
    private func goHome() {
        built.insert(.home)
        if tab != .home { tab = .home }
    }

    private func select(_ t: CCTab) {
        if model.showQuickSetup { model.showQuickSetup = false }  // first-run setup is not a trap: a tab click leaves it (it is offered again until it is completed)
        guard t != tab else { return }
        built.insert(t)
        tab = t  // no transaction animation here: it would animate (and repaint) the whole window; only the pill below is animated, by its own modifier
    }

    /// One more page per 120 ms after the window has appeared.
    private func prebuild() {
        for (i, t) in CCTab.allCases.filter({ !built.contains($0) }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 + 0.12 * Double(i)) { built.insert(t) }
        }
    }

    // MARK: sidebar

    private static let rowHeight = 40.0, rowPitch = 44.0

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                LogoView(size: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text("PutaranFile").font(.system(size: 17, weight: .semibold))
                    Text("Seret, lepas, beres.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 40).padding(.bottom, 24).padding(.horizontal, 6)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.tint.opacity(0.16))
                    .overlay(alignment: .leading) { Capsule().fill(.tint).frame(width: 3, height: 18) }
                    .frame(height: Self.rowHeight)
                    .offset(y: CGFloat(CCTab.allCases.firstIndex(of: tab) ?? 0) * Self.rowPitch)
                    .animation(.easeOut(duration: 0.085), value: tab)  // the only transition on a tab change; interruptible, so fast clicks retarget it
                VStack(spacing: Self.rowPitch - Self.rowHeight) {
                    ForEach(CCTab.allCases) { t in NavRow(tab: t, selected: tab == t) { select(t) } }
                }
            }

            Spacer(minLength: 12)
            Divider().padding(.bottom, 12)
            HStack {
                Text("v\(AppInfo.version)").font(.system(size: 11)).foregroundStyle(.tertiary).padding(.leading, 6)
                Spacer()
                Button { model.testDonut() } label: { Label("Uji Donut", systemImage: "circle.circle") }
                    .buttonStyle(AccentButtonStyle(compact: true))
                    .help("Tampilkan Donut interaktif di kursor, tanpa menyeret file")
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 16)
        .frame(width: 244)
        .background(Color.primary.opacity(0.035))
    }

    private struct NavRow: View {
        let tab: CCTab, selected: Bool, action: () -> Void
        @State private var hover = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: tab.symbol).font(.system(size: 15)).frame(width: 20)
                    Text(tab.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).frame(height: ControlCenterView.rowHeight)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hover && !selected ? 0.06 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .animation(CC.fast, value: hover)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    // MARK: pages

    @ViewBuilder private var stage: some View {
        ZStack {
            PageStack(tab: tab, built: built, make: makePage)
                .opacity(model.showQuickSetup ? 0 : 1).allowsHitTesting(!model.showQuickSetup && model.packStep == nil)
            if model.showQuickSetup {
                QuickSetupView(model: model).frame(width: 400).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {  // never a trap: the sidebar works too, and this closes it for now (it is offered again until it is completed)
                        Button { model.showQuickSetup = false } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.secondary) }
                            .buttonStyle(.plain).padding(18).help("Tutup untuk sementara").accessibilityLabel("Tutup pengaturan awal")
                    }
            }
        }
    }

    private func makePage(_ t: CCTab, _ flag: PageFlag) -> AnyView {
        AnyView(PageRoot(flag: flag, model: model) { active in AnyView(pageView(t, active: active)) })
    }

    private func pageView(_ t: CCTab, active: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.title).font(.system(size: 25, weight: .semibold))
                    Text(t.hint).font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.top, 3).padding(.bottom, 20)
                    page(t, active: active, scrollTo: { id in withAnimation(CC.fast) { proxy.scrollTo(id, anchor: .top) } })
                }
                .padding(.horizontal, 34).padding(.top, 44).padding(.bottom, 34)
                .frame(maxWidth: t.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func page(_ t: CCTab, active: Bool, scrollTo: @escaping (String) -> Void) -> some View {
        switch t {
        case .home: HomePage(model: model, jobs: jobs, setup: model.engine, active: active, go: select, scrollTo: scrollTo)
        case .general: GeneralPage(model: model, active: active)
        case .shortcuts: ShortcutsPage(model: model, active: active)
        case .donut: DonutPage(model: model)
        case .theme: ThemePage(model: model)
        case .engines: EnginesPage(model: model)
        }
    }
}
