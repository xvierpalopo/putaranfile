import AppKit
import Combine
import DonutCore

/// The menu bar icon: the donut glyph (a template image: macOS tints it for light and dark bars) when idle; while jobs run, a progress ring plus "42%" next to it.
/// A conversion has no percentage, so it shows a spinning arc. The 10 Hz timer exists only while one of those runs.
@MainActor
final class StatusIcon {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let idle = DonutGlyph.menuBarImage()
    private var spin: Timer?
    private var phase = 0.0
    private var bag = Set<AnyCancellable>()

    init(jobs: JobCenter) {
        item.button?.image = idle
        item.button?.imagePosition = .imageLeft
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        jobs.$jobs.sink { [weak self] in self?.update($0) }.store(in: &bag)  // objectWillChange: value arrives before the change lands
    }

    private func update(_ jobs: [Job]) {
        guard !jobs.isEmpty else {
            spin?.invalidate(); spin = nil
            item.button?.image = idle; item.button?.title = ""; item.button?.toolTip = "PutaranFile"
            return
        }
        let running = jobs.filter { $0.state == .running }
        let measured = running.filter { !$0.isIndeterminate }
        let pct = measured.isEmpty ? nil : measured.map(\.pct).reduce(0, +) / Double(measured.count)
        let spinning = running.isEmpty || running.contains(where: \.isIndeterminate) || (pct ?? 0) < 1
        item.button?.title = pct.map { $0 >= 1 ? " \(Int($0))%" : "" } ?? ""
        item.button?.toolTip = "\(jobs.count) job: \(jobs.map(\.title).joined(separator: ", "))"
        draw(progress: pct.map { $0 / 100 }, spinning: spinning)
        if spinning, spin == nil {
            spin = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.phase += 0.35; self?.draw(progress: nil, spinning: true) }
            }
        } else if !spinning { spin?.invalidate(); spin = nil }
    }

    private func draw(progress: Double?, spinning: Bool) {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
            let c = NSPoint(x: r.midX, y: r.midY), rad = 6.5
            NSColor.black.withAlphaComponent(0.3).setStroke()
            let track = NSBezierPath(); track.appendArc(withCenter: c, radius: rad, startAngle: 0, endAngle: 360); track.lineWidth = 2; track.stroke()
            NSColor.black.setStroke()
            let arc = NSBezierPath(); arc.lineWidth = 2; arc.lineCapStyle = .round
            if spinning {
                let a = 90 - self.phase * 180 / .pi
                arc.appendArc(withCenter: c, radius: rad, startAngle: a, endAngle: a - 100, clockwise: true)
            } else {
                arc.appendArc(withCenter: c, radius: rad, startAngle: 90, endAngle: 90 - 360 * min(max(progress ?? 0, 0.02), 1), clockwise: true)
            }
            arc.stroke()
            return true
        }
        img.isTemplate = true
        item.button?.image = img
    }
}
