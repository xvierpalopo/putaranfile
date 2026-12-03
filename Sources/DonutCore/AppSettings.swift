import Foundation

/// The few knobs that change how a Job runs. Dragging stays one click: these only pick the defaults behind it.
public struct AppSettings: Equatable, Sendable {
    public var edge = EdgeMode.standar
    public var video = VideoPreset.hevcAlpha
    public var outputFolder: URL?  // nil = next to the source file
    public var compress = CompressLevel.seimbang
    public var usage = FormatUsage()  // what was chosen how often: the Donut's Side A follows it

    public init(edge: EdgeMode = .standar, video: VideoPreset = .hevcAlpha, outputFolder: URL? = nil,
                compress: CompressLevel = .seimbang, usage: FormatUsage = FormatUsage()) {
        self.edge = edge; self.video = video; self.outputFolder = outputFolder; self.compress = compress; self.usage = usage
    }

    private enum Key { static let edge = "edgeMode", video = "videoPreset", folder = "outputFolder", compress = "compressLevel", usage = "formatUsage" }

    public static func load(_ d: UserDefaults = .standard) -> AppSettings {
        AppSettings(edge: d.string(forKey: Key.edge).flatMap(EdgeMode.init) ?? .standar,
                 video: d.string(forKey: Key.video).flatMap(VideoPreset.init) ?? .hevcAlpha,
                 outputFolder: d.string(forKey: Key.folder).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) },
                 compress: d.string(forKey: Key.compress).flatMap(CompressLevel.init) ?? .seimbang,
                 usage: FormatUsage(counts: d.object(forKey: Key.usage) as? [String: [String: Int]] ?? [:]))
    }

    public func save(_ d: UserDefaults = .standard) {
        d.set(edge.rawValue, forKey: Key.edge)
        d.set(video.rawValue, forKey: Key.video)
        d.set(outputFolder?.path ?? "", forKey: Key.folder)
        d.set(compress.rawValue, forKey: Key.compress)
        d.set(usage.counts, forKey: Key.usage)
    }
}
