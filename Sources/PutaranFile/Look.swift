import AppKit
import DonutCore
import SwiftUI

extension AccentChoice {
    /// Follows the appearance of the window it is drawn in: navy turns into a light tint on a dark window.
    var color: Color {
        let me = self
        return Color(nsColor: NSColor(name: nil) { appearance in
            let v = me.rgb(dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

extension AccentChoice {
    /// Text on a filled accent chip: the accents are light tints on a dark window, so the label turns dark there (white on #8AA4FF is 2.3:1).
    static var onFill: Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.04, green: 0.06, blue: 0.10, alpha: 1) : .white })
    }
}

extension AppearanceMode {
    /// nil = follow the system.
    var nsAppearance: NSAppearance? {
        switch self { case .sistem: nil; case .terang: NSAppearance(named: .aqua); case .gelap: NSAppearance(named: .darkAqua) }
    }
}

enum AppInfo {
    static let repo = URL(string: "https://github.com/xvierpalopo/putaranfile")!
    /// The bundle's version; a plain `swift run` has no Info.plist.
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.0" }
}
