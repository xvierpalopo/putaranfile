import AppKit
import DonutCore
import SwiftUI

extension CC {
    /// The name that fills the preview's backdrop: a busy, repeating ground to judge contrast and the frosted glass against.
    static let backdropMark = "Evans Kano · xvierpalopo"
}

/// A view that turns between two faces by one number: the opacity swap and the 3D turn both follow `flip`, so they stay together at every frame
/// of the animation (SwiftUI interpolates `animatableData` and asks for the body again).
private struct FlipRing<Front: View, Back: View>: View, Animatable {
    var flip: Double
    let front: Front, back: Back
    var animatableData: Double { get { flip } set { flip = newValue } }

    var body: some View {
        ZStack {
            front.opacity(flip < 0.5 ? 1 : 0)
            back.opacity(flip < 0.5 ? 0 : 1).rotation3DEffect(.degrees(180), axis: (0, 1, 0))  // the back face reads un-mirrored
        }
        .rotation3DEffect(.degrees(180 * flip), axis: (0, 1, 0), perspective: 0.45)
    }
}

/// The Donut as the glass would draw it, on a busy backdrop, with the real label view on top. Sectors are SwiftUI shapes (the real glass is Metal).
/// `interactive`: the pointer lights the Slice under it (a sharp fill and outline) and its name appears in the hole; turning to the other face animates.
struct LiveDonut: View {
    let settings: AppSettings
    let category: DonutCategory
    let side: Side
    var base = 0.85
    var interactive = false
    @StateObject private var m = DonutModel()
    @State private var flip = 0.0
    private let box = 340.0

    private var k: Double { base * settings.donutSize.scale }
    private func list(_ s: Side) -> [Slice] { s == .a ? m.slicesA : m.slicesB }
    private var dark: Bool { settings.glassClarity == .seimbang }

    var body: some View {
        let current = list(side), r = DonutGeometry.radii(count: current.count)
        ZStack {
            backdrop
            FlipRing(flip: flip, front: face(.a), back: face(.b))
                .frame(width: DonutGeometry.size, height: DonutGeometry.size)
                .scaleEffect(k)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: settings.donutSize)
            centreLabel(radius: r.inner)
            caption(outer: r.outer)
        }
        .frame(width: box, height: box)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onContinuousHover { phase in
            guard interactive else { return }
            switch phase {
            case .active(let p): setHover(at: p)
            case .ended: if m.hover != nil { m.hover = nil }
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: settings) { _, _ in refresh() }
        .onChange(of: category) { _, _ in refresh() }
        .onChange(of: side) { _, new in
            m.side = new; m.hover = nil
            withAnimation(.spring(response: 0.46, dampingFraction: 0.78)) { flip = new == .a ? 0 : 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pratinjau Donut \(category.title), \(side.title)")
    }

    // MARK: pieces

    private var backdrop: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.22, green: 0.38, blue: 0.74), Color(red: 0.74, green: 0.42, blue: 0.62), Color(red: 0.95, green: 0.72, blue: 0.40)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(0..<14, id: \.self) { i in  // the name, repeated and staggered
                    Text(Array(repeating: CC.backdropMark, count: 4).joined(separator: "     "))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.58)).lineLimit(1).fixedSize()
                        .offset(x: i % 2 == 0 ? 10 : -110)
                }
            }.padding(.top, 12).frame(width: box, alignment: .leading)
        }
        .allowsHitTesting(false)
    }

    private func face(_ s: Side) -> some View {
        let l = list(s), r = DonutGeometry.radii(count: l.count)
        return ZStack {
            ForEach(l.indices, id: \.self) { i in
                let hot = interactive && m.side == s && m.hover == i
                ZStack {
                    SectorShape(index: i, count: l.count, inner: r.inner, outer: r.outer).fill(.white, style: FillStyle(eoFill: true))
                    if l.count > 1 { SectorShape(index: i, count: l.count, inner: r.inner, outer: r.outer).stroke(.white, style: StrokeStyle(lineWidth: 2 * SliceShape.corner, lineJoin: .round)) }
                }
                .compositingGroup().colorMultiply(dark ? Color(white: 0.12) : .white)
                .opacity(hot ? (dark ? 0.9 : 0.52) : (dark ? 0.62 : 0.14))
                .overlay(SectorShape(index: i, count: l.count, inner: r.inner, outer: r.outer).stroke(.white.opacity(hot ? 0.95 : 0), lineWidth: 1.6))
                .animation(.easeOut(duration: 0.12), value: hot)
            }
            DonutContent(m: m).face(l, active: m.side == s)
        }
    }

    /// The hovered Slice, named in the hole.
    @ViewBuilder private func centreLabel(radius inner: Double) -> some View {
        let l = list(m.side)
        if interactive, let h = m.hover, l.indices.contains(h) {
            VStack(spacing: 2) {
                Image(systemName: l[h].symbol).font(.system(size: 15, weight: .semibold))
                Text(l[h].title).font(.system(size: 9.5, weight: .bold)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.8), radius: 1.2).shadow(color: .black.opacity(0.5), radius: 4)
            .frame(width: max(inner * 2 * k - 8, 30))
            .transition(.opacity)
            .id(l[h].id)  // a new Slice is a new label: it fades in instead of morphing
            .allowsHitTesting(false)
        }
    }

    /// Under the ring, like the real Donut's caption: what the hovered Slice does, else how this face turns.
    private func caption(outer: Double) -> some View {
        let l = list(m.side)
        let hovered = m.hover.flatMap { l.indices.contains($0) ? l[$0] : nil }
        let title = hovered?.title ?? m.summary
        let detail = hovered.map { $0.detail ?? "Lepaskan di sini" } ?? (m.slicesB.isEmpty ? "" : (m.side == .a ? "Sisi A · \(m.ways): sisi B" : "Sisi B · \(m.ways): sisi A"))
        return VStack(spacing: 1) {
            Text(title).font(.system(size: 12, weight: .semibold))
            if !detail.isEmpty { Text(detail).font(.system(size: 10)).opacity(0.85) }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(dark ? 0.95 : 0.8), radius: 1.2).shadow(color: .black.opacity(0.5), radius: 4)
        .fixedSize()
        .position(x: box / 2, y: box / 2 + outer * k + 22)
        .animation(.easeOut(duration: 0.1), value: m.hover)
        .allowsHitTesting(false)
    }

    // MARK: state

    private func setHover(at p: CGPoint) {
        let l = list(side), r = DonutGeometry.radii(count: l.count)
        let x = (Double(p.x) - box / 2) / k, y = (box / 2 - Double(p.y)) / k  // the ring's own space: centre 0, y up
        let i = SlicePlanner.hit(point: CGPoint(x: x, y: y), center: .zero, inner: r.inner, outer: r.outer, count: l.count)
        if i != m.hover { withAnimation(.easeOut(duration: 0.1)) { m.hover = i } }
    }

    private func refresh() {
        func faceOf(_ s: Side) -> [Slice] { settings.layout.apply(category.editorSlices(side: s, settings: settings), in: category) }
        m.slicesA = faceOf(.a); m.slicesB = faceOf(.b)
        m.side = side; m.hover = nil
        flip = side == .a ? 0 : 1
        m.summary = "Pratinjau \(category.title)"; m.ways = settings.flipWays; m.strongHalo = settings.glassClarity == .seimbang
    }
}

/// An annular sector with rounded corners, built like the real one: inset by corner + gap/2, then widened by a round pen (see `SliceShape`).
struct SectorShape: Shape {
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

// MARK: Lingkaran Donut

struct DonutPage: View {
    @ObservedObject var model: AppModel
    @State private var category = DonutCategory.foto
    @State private var side = Side.a

    private func rows(_ s: Side) -> [Slice] { model.settings.layout.ordered(category.editorSlices(side: s, settings: model.settings), in: category) }

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 16) {
            categories(s)
            HStack(alignment: .top, spacing: 24) {
                preview(s)
                sliceList(s).frame(minWidth: 240, maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func categories(_ s: AppSettings) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 92), spacing: 8), count: DonutCategory.allCases.count), alignment: .leading, spacing: 8) {
            ForEach(DonutCategory.allCases, id: \.self) { c in
                let on = category == c
                Button { withAnimation(CC.fast) { category = c } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: c.symbol).font(.system(size: 13)).frame(width: 16)
                        Text(c.title).font(.system(size: 12.5, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.85)
                        if s.layout.isCustomized(c) { Circle().fill(.tint).frame(width: 6, height: 6).help("Sudah diubah") }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).padding(.horizontal, 10)
                    .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(Color.primary.opacity(0.06))))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.08)), lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func preview(_ s: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LiveDonut(settings: s, category: category, side: side, interactive: true)
            HStack(spacing: 10) {
                Picker("", selection: Binding(get: { side }, set: { flipTo($0) })) { Text("Sisi A").tag(Side.a); Text("Sisi B").tag(Side.b) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                Button { flipTo(side == .a ? .b : .a) } label: {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13, weight: .semibold))
                        .rotationEffect(.degrees(side == .a ? 0 : 180))
                        .frame(width: 30, height: 26)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain).help("Balik ke \(side == .a ? "Sisi B" : "Sisi A")").accessibilityLabel("Balik sisi")
            }
            Text("Arahkan kursor ke irisan untuk menyorotnya.").font(.system(size: 11)).foregroundStyle(.tertiary)
            VStack(spacing: 2) {
                HStack { Text("Ukuran Donut").font(.system(size: 12)); Spacer(); Text(s.donutSize.title).font(.system(size: 12, weight: .semibold)) }
                Slider(value: Binding(get: { Double(DonutSize.allCases.firstIndex(of: s.donutSize) ?? 1) },
                                      set: { model.settings.donutSize = DonutSize.allCases[min(max(Int($0.rounded()), 0), 2)] }), in: 0...2, step: 1)
                HStack { Text("Kecil"); Spacer(); Text("Normal"); Spacer(); Text("Besar") }.font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }.frame(width: 300).padding(.top, 6)
        }
        .frame(width: 340, alignment: .leading)
    }

    private func flipTo(_ new: Side) { if new != side { side = new } }

    private func sliceList(_ s: AppSettings) -> some View {
        let shown = rows(side)
        let visible = shown.filter { !s.layout.isHidden($0.id, in: category) }.count
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(side.title) · seret untuk urutan, saklar untuk tampil").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
            if shown.isEmpty {
                Text("Tidak ada pilihan di sisi ini.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            } else {
                List {
                    ForEach(shown) { sl in
                        let hidden = s.layout.isHidden(sl.id, in: category)
                        HStack(spacing: 8) {
                            Image(systemName: sl.symbol).frame(width: 18).foregroundStyle(hidden ? .tertiary : .secondary)
                            Text(sl.title).foregroundStyle(hidden ? .tertiary : .primary)
                            if case .removeBG(let m) = sl.action, let why = RemoveBGAccess.whyNot(m, tier: s.profile, installed: model.installed) {
                                Text(s.profile.rank < (m == .photo ? StorageProfile.photo : .full).rank ? "di luar paket ini" : "belum terpasang").font(.system(size: 10.5)).foregroundStyle(.orange).help(why)
                            }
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
                .listStyle(.inset).scrollContentBackground(.hidden)
                .clipShape(CC.card).overlay(CC.card.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                .frame(height: CGFloat(min(shown.count, 9)) * 34 + 12)
            }
            Text("Pratinjau menampilkan semua pilihan. Donut asli hanya menampilkan yang cocok dengan jenis filenya, dan menyembunyikan Remove BG yang belum ada di paketmu.").font(.system(size: 10.5)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Reset Kategori") { model.settings.layout.reset(category) }.disabled(!s.layout.isCustomized(category))
                Button("Reset Semua ke Default") { model.settings.layout.resetAll() }.disabled(s.layout.isDefault)
            }.controlSize(.small)
        }
    }
}
