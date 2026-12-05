import AppKit
import SwiftUI

/// Whether a page is the one on screen. Each page watches only its own flag, so a tab change touches the two pages involved and no other.
@MainActor
final class PageFlag: ObservableObject {
    @Published var active: Bool
    init(active: Bool) { self.active = active }
}

/// The Control Center's pages, each in a hosting view of its own, built once and kept.
///
/// Why not one SwiftUI `ZStack` of six pages: SwiftUI (and AppKit under it, for the sliders, switches, pickers and the list) lays out the whole tree again
/// on every state change, hidden pages included, and a sidebar click changes state: ~50 ms of main-thread work per click, which is what "stutter when
/// spamming the sidebar" is. Here a click un-hides one hosting view and hides the other, with no transition at all (instant, like System Settings);
/// no page is laid out again, and a page keeps its scroll position and its choices.
struct PageStack: NSViewRepresentable {
    let tab: CCTab
    let built: Set<CCTab>
    let make: (CCTab, PageFlag) -> AnyView

    func makeNSView(context: Context) -> PageStackView { PageStackView() }
    func updateNSView(_ v: PageStackView, context: Context) { v.update(tab: tab, built: built, make: make) }
}

final class PageStackView: NSView {
    private struct Page { let view: NSHostingView<AnyView>; let flag: PageFlag }
    private var pages: [CCTab: Page] = [:]
    private var current: CCTab?

    override var isFlipped: Bool { true }

    /// Only the page on screen takes the pointer. A hosting view keeps answering `hitTest` while it is hidden (SwiftUI replies wherever its own tree has
    /// something that can be clicked or scrolled, `isHidden` or not), and the pages built later sit ABOVE the visible one: they swallowed its clicks wherever
    /// their hidden layout had a control, a scroller or a hit area, so switches, chips and buttons on the page in front stopped answering.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let t = current, let page = pages[t] else { return nil }
        return page.view.hitTest(convert(point, from: superview))
    }

    @MainActor func update(tab: CCTab, built: Set<CCTab>, make: (CCTab, PageFlag) -> AnyView) {
        for t in CCTab.allCases where built.contains(t) && pages[t] == nil {
            let flag = PageFlag(active: t == tab)
            let host = NSHostingView(rootView: make(t, flag))
            host.sizingOptions = []  // the window decides the size, not the page
            host.frame = bounds; host.autoresizingMask = [.width, .height]
            host.wantsLayer = true
            host.isHidden = t != tab; host.alphaValue = t == tab ? 1 : 0
            addSubview(host)
            pages[t] = Page(view: host, flag: flag)
        }
        if current != tab { show(tab) }
    }

    /// Instant: one hosting view is un-hidden and the others hidden in the same pass (like System Settings). There is no transition to wait for or to interrupt,
    /// so a quick series of clicks just lands on the last tab.
    @MainActor private func show(_ t: CCTab) {
        guard let new = pages[t] else { return }
        current = t
        // the flags change after this update pass (publishing from inside a view update is not allowed)
        let flags = pages.map { ($0.value.flag, $0.key == t) }
        DispatchQueue.main.async { for (f, on) in flags where f.active != on { f.active = on } }
        // (no re-ordering of the subviews: removing and re-adding a hosting view redraws the whole page and fires its onAppear every time)
        for (k, p) in pages where k != t { p.view.isHidden = true }
        new.view.alphaValue = 1
        new.view.isHidden = false
    }
}

/// A page's root: the accent colour (a separate hosting view does not inherit the window's `.tint`) and its own activity flag.
struct PageRoot: View {
    @ObservedObject var flag: PageFlag
    @ObservedObject var model: AppModel
    let content: (Bool) -> AnyView

    var body: some View { content(flag.active).tint(model.settings.accent.color) }
}
