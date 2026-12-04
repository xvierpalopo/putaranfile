import Foundation

/// One press-drag-release of the trigger mouse button, as pure state (no AppKit, no clock of its own: the caller passes the time).
/// It decides when the Donut opens: the drag has covered `dragDistance`, the file drag is real, and then either the modifier is held
/// (opens at once) or, with Hold-to-Open, the pointer has stayed still for `holdToOpenMs`. The AppKit `DragTrigger` only feeds it events and a timer.
public struct DragSession: Sendable {
    public enum Outcome: Equatable, Sendable { case none, open }

    public let originX: Double, originY: Double
    /// The drag is past `dragDistance` and is a real file drag.
    public private(set) var reached = false
    public private(set) var opened = false
    private var anchorX = 0.0, anchorY = 0.0, anchorAt = 0.0

    public init(x: Double, y: Double) { originX = x; originY = y }

    /// A pointer sample while the button is down. `isFileDrag` is asked lazily, and only once the drag is long enough and something could open the Donut:
    /// every other drag in the system costs a few comparisons and never touches the pasteboard.
    public mutating func move(x: Double, y: Double, at time: Double, held: ModifierKeys, settings: AppSettings, isFileDrag: () -> Bool) -> Outcome {
        guard !opened else { return .none }
        if !reached {
            guard settings.dragDistanceReached(dx: x - originX, dy: y - originY) else { return .none }
            guard settings.triggers(with: held) || settings.holdOpens else { return .none }
            guard isFileDrag() else { return .none }
            reached = true; anchorX = x; anchorY = y; anchorAt = time
        }
        if settings.triggers(with: held) { opened = true; return .open }
        if settings.holdOpens, moved(x, y) { anchorX = x; anchorY = y; anchorAt = time }  // still moving: the pause starts over
        return .none
    }

    /// The hold timer fired with the pointer at (x, y).
    public mutating func tick(x: Double, y: Double, at time: Double, settings: AppSettings) -> Outcome {
        guard !opened, reached, settings.holdOpens else { return .none }
        if moved(x, y) { anchorX = x; anchorY = y; anchorAt = time; return .none }
        guard settings.holdElapsed(stillMs: ((time - anchorAt) * 1000).rounded()) else { return .none }  // whole milliseconds: 1.45 - 1.0 is 449.99999… as a Double
        opened = true
        return .open
    }

    /// When the hold would elapse if the pointer stayed where it is (the caller's one-shot timer). nil = nothing to wait for.
    public func holdDeadline(settings: AppSettings) -> Double? {
        guard !opened, reached, settings.holdOpens else { return nil }
        return anchorAt + Double(settings.holdToOpenMs) / 1000
    }

    private func moved(_ x: Double, _ y: Double) -> Bool { abs(x - anchorX) > AppSettings.holdTolerance || abs(y - anchorY) > AppSettings.holdTolerance }
}
