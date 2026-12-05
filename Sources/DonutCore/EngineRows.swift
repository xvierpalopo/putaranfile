import Foundation

// v0.4.0: the status table of Engine & Tentang lists what each thing DOES, not what it is made of: five rows, always the same five, in this order.
// `Setup.status` still checks the parts (filee, ffmpeg, Python, the AI program, the models) because that is what gets installed; these rows are
// what the screens say about them. Pure value types: ported name for name to windows/PutaranFile.Core (docs/WINDOWS-SYNC.md §2.5).

public struct EngineRow: Identifiable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case converter, ffmpeg, python, photoAI, videoAI }

    public enum State: Equatable, Sendable {
        case ready(inApp: Bool)  // installed (inApp: the app package carries it, nothing was downloaded)
        case missing(bytes: Int64)  // not there; `bytes` is what installing it downloads (0 = not something the app downloads)
        case outside  // the chosen pack does not use it
    }

    public let kind: Kind
    public let state: State
    public let fix: String?  // a Terminal command to copy (FFmpeg and Python only)
    public var id: Kind { kind }

    public var title: String {
        switch kind {
        case .converter: "Konverter file (filee)"
        case .ffmpeg: "FFmpeg (video & audio)"
        case .python: "Python 3.12 (runtime AI)"
        case .photoAI: "AI Hapus Latar Foto (BiRefNet)"
        case .videoAI: "AI Hapus Latar Video (MatAnyone · PyTorch)"
        }
    }

    /// The name without the parenthesis: for a sentence ("Belum terpasang: AI Hapus Latar Foto, FFmpeg").
    public var shortTitle: String {
        switch kind {
        case .converter: "Konverter file"; case .ffmpeg: "FFmpeg"; case .python: "Python 3.12"; case .photoAI: "AI Hapus Latar Foto"; case .videoAI: "AI Hapus Latar Video"
        }
    }

    /// Fine = installed, or not needed by this pack.
    public var ok: Bool { if case .missing = state { false } else { true } }
    public var isMissing: Bool { !ok }

    /// The right-hand text of the row. `size` formats a byte count the way the screen does ("1,4 GB").
    public func detail(size: (Int64) -> String) -> String {
        switch state {
        case .ready(let inApp): return inApp ? "Sudah termasuk di app" : "Terpasang"
        case .outside: return "Di luar paket ini"
        case .missing(let bytes):
            if bytes > 0 { return "Belum terpasang · unduh \(kind == .videoAI ? "tambahan " : "")±\(size(bytes))" }
            return fix != nil ? "Belum terpasang · pasang lewat Terminal:" : "Belum terpasang"
        }
    }
}

extension Setup {
    /// The five rows for `profile`. `status` is `Setup.status(profile:)` of the same environment (it already did the file checks for the first three).
    public static func rows(status: EngineStatus, profile: StorageProfile, env: Runtime.Env = Runtime.processEnv) -> [EngineRow] {
        func part(_ kind: EngineRow.Kind, _ p: EnginePart, bytes: Int64 = 0) -> EngineRow {
            guard let i = status.items.first(where: { $0.part == p }) else { return EngineRow(kind: kind, state: .outside, fix: nil) }
            return EngineRow(kind: kind, state: i.ok ? .ready(inApp: i.bundled) : .missing(bytes: bytes), fix: i.fix)
        }
        let converter = part(.converter, .filee, bytes: 143_000_000)
        let ffmpeg = part(.ffmpeg, .ffmpeg)
        let python = part(.python, .python)

        // The two AI rows look at their own pack's parts, whatever pack is chosen: "photo" is the photo program and BiRefNet, "video" adds PyTorch and MatAnyone.
        func ai(_ p: StorageProfile) -> (ok: Bool, inApp: Bool) {
            let e = engineState(profile: p, env: env), m = modelsState(profile: p, env: env)
            return (e.ok && m.ok, e.bundled && m.bundled)
        }
        func bytes(_ p: StorageProfile) -> Int64 { aiDownloadBytes(profile: p, status: Setup.status(env: env, profile: p), env: env) }
        let photo: EngineRow = {
            guard profile.rank >= StorageProfile.photo.rank else { return EngineRow(kind: .photoAI, state: .outside, fix: nil) }
            let a = ai(.photo)
            return EngineRow(kind: .photoAI, state: a.ok ? .ready(inApp: a.inApp) : .missing(bytes: bytes(.photo)), fix: nil)
        }()
        let video: EngineRow = {
            guard profile.rank >= StorageProfile.full.rank else { return EngineRow(kind: .videoAI, state: .outside, fix: nil) }
            let a = ai(.full)
            return EngineRow(kind: .videoAI, state: a.ok ? .ready(inApp: a.inApp) : .missing(bytes: max(bytes(.full) - bytes(.photo), 0)), fix: nil)
        }()
        return [converter, ffmpeg, python, photo, video]
    }
}
