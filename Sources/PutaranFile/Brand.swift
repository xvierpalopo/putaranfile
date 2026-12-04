import AppKit
import DonutCore
import SwiftUI

/// The logo and the menu bar glyph. The Dock/Finder icon is `AppIcon.icns` in the bundle; the in-app logo is `logo.png` next to it
/// (both made from `assets/PutaranFile-icon.png` by `scripts/make-macos-icons.sh`). A missing file never breaks a screen: a drawn tile stands in.
enum Brand {
    /// `Contents/Resources/logo.png` in the app; from a bare `swift run` binary (self-test, development) the checkout's `assets/macos/logo.png`.
    /// The checkout lookup never runs from an `.app`, the same rule as the tools folder.
    static let logo: NSImage? = {
        if let u = Bundle.main.url(forResource: "logo", withExtension: "png"), let i = NSImage(contentsOf: u) { return i }
        guard !Bundle.main.bundlePath.hasSuffix(".app") else { return nil }
        var dir = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0]).deletingLastPathComponent()
        for _ in 0..<8 {
            let f = dir.appendingPathComponent("assets/macos/logo.png")
            if let i = NSImage(contentsOf: f) { return i }
            dir.deleteLastPathComponent()
        }
        return nil
    }()

    /// The Dock icon of a development run (inside an `.app` the bundle's `AppIcon.icns` does it).
    static func applyDevelopmentIcon() {
        guard !Bundle.main.bundlePath.hasSuffix(".app"), let l = logo else { return }
        NSApp.applicationIconImage = l
    }
}

/// The squircle logo at `size` points, with the soft shadow the sidebar and the About card use.
struct LogoView: View {
    var size: CGFloat = 44
    var shadow = true

    var body: some View {
        Group {
            if let l = Brand.logo {
                Image(nsImage: l).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(.tint)
                    .overlay(DonutGlyphShape().stroke(AccentChoice.onFill, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round, lineJoin: .round)).padding(size * 0.2))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(shadow ? 0.28 : 0), radius: size * 0.1, y: size * 0.045)
        .accessibilityHidden(true)
    }
}
