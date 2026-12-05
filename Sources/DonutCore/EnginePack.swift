import Foundation

// v0.4.0: what the three engine packs (`StorageProfile`) mean for the Donut, and how moving to a smaller pack is confirmed. Pure value types, no
// AppKit: the same rules are unit-tested here and ported name for name to windows/PutaranFile.Core (docs/WINDOWS-SYNC.md §2.2 and §2.3).

/// Which AI engines are really on disk (bundled in the app package or downloaded), whatever pack is chosen.
public struct InstalledEngines: Equatable, Sendable {
    public var photo = false, video = false
    public init(photo: Bool = false, video: Bool = false) { self.photo = photo; self.video = video }
    public static let all = InstalledEngines(photo: true, video: true)
}

/// Where Remove BG may be offered (Donut, quick-action chips, the Finder Quick Action): the chosen pack allows it AND its engine is installed.
///
/// | pack            | photo | video |
/// |-----------------|-------|-------|
/// | Konversi saja   | no    | no    |
/// | + Remove BG Foto| yes   | no    |
/// | + Foto & Video  | yes   | yes   |
///
/// A smaller pack hides what it does not include even when the files are still on disk (they stay for a way back); a bigger pack whose engine is
/// not installed yet hides it too, so a Slice never leads to "mesin belum terpasang".
public struct RemoveBGAccess: Equatable, Sendable {
    public var photo: Bool, video: Bool
    public init(photo: Bool, video: Bool) { self.photo = photo; self.video = video }

    public static let all = RemoveBGAccess(photo: true, video: true)
    public static let none = RemoveBGAccess(photo: false, video: false)

    public func allows(_ m: Media) -> Bool { m == .photo ? photo : video }

    /// What the pack alone permits (every engine assumed installed): previews, and the default of `SlicePlanner`.
    public static func tier(_ p: StorageProfile) -> RemoveBGAccess { RemoveBGAccess(photo: p.rank >= StorageProfile.photo.rank, video: p.rank >= StorageProfile.full.rank) }

    public static func resolve(tier p: StorageProfile, installed: InstalledEngines) -> RemoveBGAccess {
        let t = tier(p)
        return RemoveBGAccess(photo: t.photo && installed.photo, video: t.video && installed.video)
    }

    /// Why Remove BG for `m` is not offered, in words; nil when it is.
    public static func whyNot(_ m: Media, tier p: StorageProfile, installed: InstalledEngines) -> String? {
        let need = m == .photo ? StorageProfile.photo : .full, name = m == .photo ? "Foto" : "Video"
        if p.rank < need.rank { return "Remove BG \(name) butuh paket “\(need.title)”. Ganti di Engine & Tentang." }
        if !(m == .photo ? installed.photo : installed.video) { return "AI Hapus Latar \(name) belum terpasang. Tekan Siapkan Engine di Beranda." }
        return nil
    }
}

extension Setup {
    /// Both engines, as they are on disk right now (cheap: file checks only). The photo engine needs the Python packages and BiRefNet; video adds
    /// PyTorch, MatAnyone's source and its weights.
    public static func installedEngines(env: Runtime.Env = Runtime.processEnv) -> InstalledEngines {
        InstalledEngines(photo: engineState(profile: .photo, env: env).ok && modelsState(profile: .photo, env: env).ok,
                         video: engineState(profile: .full, env: env).ok && modelsState(profile: .full, env: env).ok)
    }
}

/// Moving to a smaller pack while its bigger parts are still on disk. Nothing is ever deleted silently; the user chooses, twice for the destructive way:
///
/// ```
///   start ─ nothing to lose (upgrade, same pack, or nothing on disk) ──────────────▶ apply(target)
///        └─ AI files on disk ▶ keepOrDelete  ── keep ────────────────────────────▶ apply(target)       files stay
///                                  │           ── cancel ──────────────────────────▶ abort              pack unchanged
///                                  └─ askDelete ▶ confirmDelete ── confirmDelete ──▶ deleteThenApply     files go, then the pack changes
///                                                        └──────── cancel ─────────▶ abort              pack unchanged, nothing deleted
/// ```
/// An event that does not belong to the step (a `confirmDelete` while still on the first question) changes nothing.
public enum PackChange {
    /// What is on disk, in bytes (from `StorageUsage`).
    public struct Disk: Equatable, Sendable {
        public var video: Int64, photo: Int64
        public init(video: Int64, photo: Int64) { self.video = video; self.photo = photo }
        public init(_ u: StorageUsage) { self.init(video: u.video, photo: u.photoModel + u.engine) }
    }

    public struct Component: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable { case video, photo }
        public let kind: Kind
        public let title: String
        public let bytes: Int64
        public var id: Kind { kind }
    }

    public struct Plan: Equatable, Sendable {
        public let from: StorageProfile, to: StorageProfile
        public let components: [Component]  // what the smaller pack no longer uses and is still on disk
        public var bytes: Int64 { components.reduce(0) { $0 + $1.bytes } }
        /// Photo parts go with the venv, models and MatAnyone together (`Storage.removeAI`); video alone is `Storage.removeVideo`.
        public var includesPhoto: Bool { components.contains { $0.kind == .photo } }
        /// What stops working until it is downloaded again, in words for the question: "Hapus Latar Foto dan Video", or just one of them.
        public var featureName: String {
            includesPhoto ? (components.contains { $0.kind == .video } ? "Hapus Latar Foto dan Video" : "Hapus Latar Foto") : "Hapus Latar Video"
        }
    }

    public enum Step: Equatable, Sendable {
        case keepOrDelete(Plan)  // Tahap 1: Pindah Paket, Simpan File AI / Hapus File AI untuk Hemat Ruang… / Batal
        case confirmDelete(Plan)  // Tahap 2: Ya, Hapus Permanen / Batal
        public var plan: Plan { switch self { case .keepOrDelete(let p), .confirmDelete(let p): p } }
    }

    public enum Event: Equatable, Sendable { case keep, askDelete, confirmDelete, cancel }

    public enum Start: Equatable, Sendable { case apply(StorageProfile), ask(Step) }

    /// What the caller must do when the flow ends.
    public enum Effect: Equatable, Sendable {
        case apply(StorageProfile)  // change the pack, touch no file
        case deleteThenApply(Plan, StorageProfile)  // delete `plan`'s files; only if that worked, change the pack
        case abort  // the pack stays as it was
    }

    public static func start(current: StorageProfile, target: StorageProfile, disk: Disk) -> Start {
        guard target.rank < current.rank else { return .apply(target) }  // bigger or same: never asks
        var parts: [Component] = []
        if target.rank < StorageProfile.full.rank, disk.video > 0 { parts.append(Component(kind: .video, title: "AI Hapus Latar Video (MatAnyone · PyTorch)", bytes: disk.video)) }
        if target.rank < StorageProfile.photo.rank, disk.photo > 0 { parts.append(Component(kind: .photo, title: "AI Hapus Latar Foto (BiRefNet)", bytes: disk.photo)) }
        return parts.isEmpty ? .apply(target) : .ask(.keepOrDelete(Plan(from: current, to: target, components: parts)))
    }

    /// One transition. `next` = the question to show now (nil once the flow is over); `effect` = what to do, set exactly when it is over.
    public static func reduce(_ step: Step, _ e: Event) -> (next: Step?, effect: Effect?) {
        switch (step, e) {
        case (.keepOrDelete(let p), .keep): return (nil, .apply(p.to))
        case (.keepOrDelete(let p), .askDelete): return (.confirmDelete(p), nil)
        case (.confirmDelete(let p), .confirmDelete): return (nil, .deleteThenApply(p, p.to))
        case (_, .cancel): return (nil, .abort)
        default: return (step, nil)
        }
    }

    /// The destructive part of `deleteThenApply`, inside the runtime home only (`Storage.guardedRemove` refuses anything else).
    public static func delete(_ plan: Plan, env: Runtime.Env = Runtime.processEnv) throws {
        if plan.includesPhoto { try Storage.removeAI(env: env) } else { try Storage.removeVideo(env: env) }
    }
}

extension Storage {
    /// What the pack dialog needs, measured now and without walking the app package or `filee` (`usage` does): the Video module and the photo AI
    /// (venv and models in app data). Off the main thread.
    public static func packDisk(env: Runtime.Env = Runtime.processEnv) -> PackChange.Disk {
        let home = Runtime.home(env: env), rembg = home.appendingPathComponent("smart-rembg")
        let video = videoPaths(rembg).map(SetupRunner.size(of:)).reduce(0, +)
        let torchPart = sitePackages(rembg).map { s in videoPaths(rembg).filter { $0.path.hasPrefix(s.path) }.map(SetupRunner.size(of:)).reduce(0, +) } ?? 0
        let venv = max(SetupRunner.size(of: rembg.appendingPathComponent(".venv")) - torchPart, 0)
        return PackChange.Disk(video: video, photo: SetupRunner.size(of: rembg.appendingPathComponent("models/BiRefNet-general.onnx")) + venv)
    }
}

/// Every word the pack question and the delete confirmations say, in one place: the screens only lay them out, and Windows copies them as they are.
/// `size` formats a byte count the way the screen does ("1,17 GB"). Short, plain, and always the same three facts when something is deleted:
/// what goes, how much room it frees, and that the feature needs a new download afterwards.
public enum DeleteCopy {
    // moving to a smaller pack: Tahap 1
    public static func moveTitle(_ p: PackChange.Plan) -> String { "Pindah ke “\(p.to.title)”?" }
    public static let moveBody = "File AI di bawah tidak dipakai paket ini, tapi masih ada di disk. Tidak ada yang dihapus kecuali kamu minta."
    public static let keepButton = "Pindah Paket, Simpan File AI"
    public static let keepHint = "Pilihan Hapus Latar di Donut menyesuaikan paket baru. File tetap ada, jadi pindah balik tidak perlu unduh ulang."
    public static let askDeleteButton = "Hapus File AI untuk Hemat Ruang…"
    public static let cancelButton = "Batal"
    // Tahap 2
    public static func deleteTitle(_ p: PackChange.Plan, size: (Int64) -> String) -> String { "Hapus ±\(size(p.bytes)) file AI?" }
    public static let deleteSubtitle = "Dihapus permanen dan tidak bisa dibatalkan."
    public static func deleteBody(_ p: PackChange.Plan, size: (Int64) -> String) -> String {
        "File langsung dihapus dari disk (tidak lewat Tempat Sampah). \(p.featureName) tidak bisa dipakai lagi sampai diunduh ulang (±\(size(p.bytes)), butuh internet)."
    }
    public static let confirmButton = "Ya, Hapus Permanen"
    public static let deletingButton = "Menghapus…"
    // what the Paket engine card says afterwards
    public static func keptNote(_ p: PackChange.Plan, size: (Int64) -> String) -> String { "Pindah ke “\(p.to.title)”. File AI (±\(size(p.bytes))) tetap ada; bisa balik tanpa unduh ulang." }
    public static func deletedNote(_ p: PackChange.Plan, size: (Int64) -> String) -> String { "Pindah ke “\(p.to.title)”. File AI dihapus, ±\(size(p.bytes)) dibebaskan." }
    public static func failedNote(_ why: String) -> String { "Gagal menghapus, paket tidak diubah: \(why)" }

    /// The two delete buttons of the Penyimpanan card: "Hapus AI Video" and "Hapus Semua AI".
    public struct Confirm: Equatable, Sendable { public let title: String, message: String, button: String, done: String }
    public static func aiVideo(bytes: Int64, size: (Int64) -> String) -> Confirm {
        Confirm(title: "Hapus AI Video?",
                message: "AI Hapus Latar Video (±\(size(bytes))) dihapus permanen. Hapus Latar Video tidak bisa dipakai lagi sampai diunduh ulang lewat Siapkan Engine (butuh internet). Hapus Latar Foto tetap jalan.",
                button: "Hapus Permanen", done: "AI Video dihapus.")
    }
    public static func allAI(bytes: Int64, size: (Int64) -> String) -> Confirm {
        Confirm(title: "Hapus semua file AI?",
                message: "AI Hapus Latar Foto dan Video (±\(size(bytes))) dihapus permanen. Hapus Latar tidak bisa dipakai lagi sampai diunduh ulang lewat Siapkan Engine (butuh internet). Konversi dan kompres tetap jalan.",
                button: "Hapus Permanen", done: "Semua file AI dihapus.")
    }
    public static func duplicates(_ names: String, bytes: Int64, size: (Int64) -> String) -> Confirm {
        Confirm(title: "Bersihkan salinan ganda?",
                message: "Menghapus ±\(size(bytes)) salinan lama (\(names)). App memakai file yang sama di dalam app, jadi tidak ada fitur yang hilang.",
                button: "Bersihkan", done: "Salinan ganda dibersihkan.")
    }
}
