import Foundation

/// The target size of a converted or compressed video (Pengaturan > Umum > Ukuran video). The number is the SHORT side, so a vertical video
/// (1080x1920) at 720p becomes 720x1280, not a 405x720 sliver. The raw value is the persisted spelling (`videoResolution`): never rename.
///
/// Rules, identical on Windows (docs/WINDOWS-SYNC.md):
/// - the aspect ratio is kept; one formula scales both sides by `target / shortSide`, and the short side lands exactly on the target;
/// - never upscale: a video whose short side is already at or under the target keeps its size (an odd side is trimmed by one pixel, never grown);
/// - both sides always come out EVEN (the nearest even number when shrinking), because H.264, HEVC, VideoToolbox and VP9 refuse odd sizes with 4:2:0 chroma;
/// - from 240p down the audio is re-encoded at a small bitrate, or the file would not get as small as the picture does.
public enum VideoResolution: String, CaseIterable, Codable, Sendable {
    case asli
    case p1080 = "1080p", p720 = "720p", p480 = "480p", p360 = "360p", p240 = "240p", p144 = "144p"

    /// Target short side in pixels; nil = leave the size alone.
    public var shortSide: Int? {
        switch self {
        case .asli: nil; case .p1080: 1080; case .p720: 720; case .p480: 480; case .p360: 360; case .p240: 240; case .p144: 144
        }
    }

    public var title: String { self == .asli ? "Asli (Tanpa ubah)" : rawValue }
    public var shortTitle: String { self == .asli ? "Asli" : rawValue }
    public var hint: String {
        switch self {
        case .asli: "Ukuran video tidak diubah."
        case .p1080, .p720: "Rapi di layar besar. Ukuran file turun bila videonya lebih besar dari ini."
        case .p480, .p360: "Ringan untuk dikirim lewat chat. Video yang sudah lebih kecil tetap seperti aslinya."
        case .p240, .p144: "Sangat kecil, gambar kasar. Suara ikut dihemat (\(audioBitrate ?? "")) supaya filenya benar-benar ringan."
        }
    }

    /// Audio bitrate when the size is this small; nil = the audio keeps its usual treatment (copied as it is).
    public var audioBitrate: String? { self == .p240 ? "96k" : self == .p144 ? "64k" : nil }

    /// The exact size ffmpeg's `scaleFilter` produces for a source of `width` x `height`: the rule above, in integers (the filter's products and
    /// quotients are exact in floating point wherever it matters, so this and ffmpeg always agree).
    public func outputSize(width w: Int, height h: Int) -> (width: Int, height: Int) {
        guard let t = shortSide, w > 0, h > 0 else { return (w, h) }
        let s = min(w, h)
        // s <= t: keep, trimmed to even. Otherwise d * t / s halved and rounded to the nearest whole number, doubled: 1920x1080 at 480p is 854x480.
        func fit(_ d: Int) -> Int { max(2, s <= t ? d / 2 * 2 : (d * t + s) / (2 * s) * 2) }
        return (fit(w), fit(h))
    }

    /// The `-vf` value (scale + square pixels). nil = no filter at all. Written once and used for every container.
    public var scaleFilter: String? {
        guard let t = shortSide else { return nil }
        func side(_ v: String) -> String { "max(2,if(lte(min(iw,ih),\(t)),trunc(\(v)/2)*2,round(\(v)*\(t)/min(iw,ih)/2)*2))" }
        return "scale=w='\(side("iw"))':h='\(side("ih"))':flags=lanczos,setsar=1"
    }
}
