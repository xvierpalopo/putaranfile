import AppKit
import DonutCore
import SwiftUI

// The pieces every Control Center page is made of. Animations here are all event-driven (a hover, a press, a selection) and last 120-150 ms:
// nothing in this file repeats or runs while the window sits idle.

enum CC {
    static let fast = Animation.easeOut(duration: 0.13)
    static let card = RoundedRectangle(cornerRadius: 14, style: .continuous)
}

/// A filled accent button: the label turns dark on the light dark-mode tint (white on #AE84F4 would be 2.6:1). Dimmed when disabled.
struct AccentButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(AccentChoice.onFill)
            .padding(.horizontal, compact ? 11 : 16).padding(.vertical, compact ? 6 : 8)
            .background(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous).fill(.tint))
            .opacity(enabled ? (c.isPressed ? 0.82 : 1) : 0.4)
            .animation(CC.fast, value: c.isPressed)
    }
}

/// The quiet sibling of the accent button: same shape, a neutral fill. For the second choice next to a primary action.
struct QuietButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, compact ? 11 : 16).padding(.vertical, compact ? 6 : 8)
            .background(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous).fill(Color.primary.opacity(c.isPressed ? 0.17 : 0.09)))
            .opacity(enabled ? 1 : 0.45)
            .animation(CC.fast, value: c.isPressed)
    }
}

/// Only for what cannot be undone: a deep red that holds white text in both appearances.
struct DangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(red: 0.78, green: 0.15, blue: 0.15)))
            .opacity(enabled ? (c.isPressed ? 0.82 : 1) : 0.45)
            .animation(CC.fast, value: c.isPressed)
    }
}

/// A radio button in the accent colour (the system one stays macOS blue whatever the app's accent is).
struct RadioDot: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.38)), lineWidth: on ? 2 : 1.4)
            if on { Circle().fill(.tint).padding(4) }
        }
        .frame(width: 17, height: 17)
        .animation(CC.fast, value: on)
        .accessibilityHidden(true)
    }
}

/// A grouped block: a title and its controls on a raised, hairline-bordered surface.
struct CCCard<Content: View>: View {
    let title: String?
    var padding = 16.0
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary) }
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CC.card.fill(Color.primary.opacity(0.045)))
        .overlay(CC.card.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

/// A switch with a title and a one-line explanation.
struct CCSwitch: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let hint { Text(hint).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(disabled)
        }
        .opacity(disabled ? 0.55 : 1)
    }
}

/// A row of mutually exclusive choices that wraps onto several lines when it must.
struct CCChoice<T: Hashable>: View {
    let options: [T]
    let selection: T
    let title: (T) -> String
    let pick: (T) -> Void
    var minWidth = 118.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(options, id: \.self) { o in
                Chip(title: title(o), selected: selection == o) { pick(o) }
            }
        }
    }

    private struct Chip: View {
        let title: String, selected: Bool, action: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: action) {
                Text(title).font(.system(size: 12.5, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(hover ? 0.12 : 0.07))))
                    .foregroundStyle(selected ? AnyShapeStyle(AccentChoice.onFill) : AnyShapeStyle(.primary))
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .animation(CC.fast, value: hover)
            .animation(CC.fast, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// A short explanation under a control; `warn` turns it orange.
struct CCNote: View {
    let text: String
    var warn = false
    init(_ text: String, warn: Bool = false) { self.text = text; self.warn = warn }

    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { if warn { Image(systemName: "exclamationmark.triangle.fill") } }
            .labelStyle(NoteLabelStyle(warn: warn))
            .font(.system(size: 11.5))
            .foregroundStyle(warn ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
    }

    private struct NoteLabelStyle: LabelStyle {
        let warn: Bool
        func makeBody(configuration c: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: warn ? 6 : 0) { if warn { c.icon }; c.title }
        }
    }
}

/// A slider with the value beside its title. The value follows the thumb while it moves; the setting is saved when it is let go
/// (a save writes every preference, and the drag would otherwise save sixty times a second).
struct CCStepSlider: View {
    let title: String, unit: String
    let range: ClosedRange<Int>
    let step: Int
    let value: Int
    var hint: String?
    let commit: (Int) -> Void
    @State private var live: Double

    init(title: String, unit: String, range: ClosedRange<Int>, step: Int, value: Int, hint: String? = nil, commit: @escaping (Int) -> Void) {
        self.title = title; self.unit = unit; self.range = range; self.step = step; self.value = value; self.hint = hint; self.commit = commit
        _live = State(initialValue: Double(value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12.5))
                Spacer()
                Text("\(Int(live.rounded())) \(unit)").font(.system(size: 12.5, weight: .semibold).monospacedDigit())
            }
            Slider(value: $live, in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step)) { editing in
                if !editing { let v = Int(live.rounded()); if v != value { commit(v) } }
            }
            .accessibilityLabel(title)
            HStack {
                Text("\(range.lowerBound) \(unit)"); Spacer(); Text("\(range.upperBound) \(unit)")
            }.font(.system(size: 10.5)).foregroundStyle(.tertiary)
            if let hint { CCNote(hint).padding(.top, 2) }
        }
        .onChange(of: value) { _, new in live = Double(new) }  // reset from elsewhere
    }
}

/// A key cap, as the shortcut recorder draws it.
struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 11).padding(.vertical, 5).frame(minWidth: 34)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 0, y: 1.5)
    }
}
