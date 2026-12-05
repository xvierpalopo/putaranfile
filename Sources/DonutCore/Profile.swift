import CryptoKit
import Foundation

/// What gets installed (First-Run Quick Setup, `PutaranFile --setup --profile`). Raw value = `smart-rembg setup --profile`.
public enum StorageProfile: String, CaseIterable, Codable, Sendable {
    case core, photo, full

    public var title: String {
        switch self { case .core: "Konversi saja"; case .photo: "+ Remove BG Foto"; case .full: "+ Foto & Video" }
    }
    public var detail: String {
        switch self {
        case .core: "Konversi & kompres file saja. Paling ringan."
        case .photo: "Tambah hapus latar foto otomatis (BiRefNet)."
        case .full: "Tambah hapus latar foto & video (MatAnyone · PyTorch)."
        }
    }
    /// Disk the profile occupies, MEASURED (docs/HANDOFF.md: installed from nothing, `--no-cache-dir`, nothing left in `.downloads`).
    public var estimateBytes: Int64 { switch self { case .core: 312_000_000; case .photo: 1_840_000_000; case .full: 2_510_000_000 } }
    public var needsPython: Bool { self != .core }
    public var rank: Int { switch self { case .core: 0; case .photo: 1; case .full: 2 } }
}

/// `--device` of smart-rembg: Otomatis (best accelerator found) or CPU only.
public enum DeviceMode: String, CaseIterable, Codable, Sendable {
    case auto, cpu
    public var title: String { self == .auto ? "Otomatis (Disarankan)" : "CPU saja" }
}

/// The accelerator this Mac has and what each kind of job runs on. Apple Silicon is the only target of the macOS app.
/// Windows detection lives in the C# app; both sides share the vendor names and the choices of `smart_rembg/hardware.py`.
public struct Hardware: Equatable, Sendable {
    public var vendor = "apple"  // apple | nvidia | amd | intel | cpu
    public var name: String

    public static func detect() -> Hardware {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        let name = String(cString: buf)
        #if arch(arm64)
        return Hardware(vendor: "apple", name: name.isEmpty ? "Apple Silicon" : name)
        #else
        return Hardware(vendor: "cpu", name: name.isEmpty ? "Intel Mac" : name)
        #endif
    }

    /// What the card says for `mode`: where photos, video and the encoder run.
    public func lines(mode: DeviceMode) -> [String] {
        guard vendor == "apple", mode == .auto else { return ["Hapus latar foto: CPU", "Hapus latar video: CPU", "Simpan video: x264 (CPU)"] }
        // BiRefNet on the CPU provider measured >20x faster than CoreML's (docs/HANDOFF.md); video matting runs on the GPU (mps)
        return ["Hapus latar foto: CPU (di Mac ini lebih cepat dari GPU)", "Hapus latar video: GPU Apple (MPS)", "Simpan video: VideoToolbox / x264"]
    }
}

/// Disk the PutaranFile runtime uses, and the two things the user can throw away to get it back.
public struct StorageUsage: Equatable, Sendable {
    public var filee: Int64 = 0, photoModel: Int64 = 0, engine: Int64 = 0, video: Int64 = 0
    public var bundled: Int64 = 0  // inside the app package (not app data): shown, but deleting the app is how it goes away
    public var total: Int64 { filee + photoModel + engine + video }
}

/// A copy in app data that the app package already provides (same SHA256, or an engine the package covers): safe to delete, the bundled one is used.
public struct Duplicate: Equatable, Sendable, Identifiable {
    public let path: URL
    public let title: String
    public let bytes: Int64
    public var id: String { path.path }
}

public enum Storage {
    /// Folders in site-packages that only the video module needs (PyTorch and what MatAnyone pulls in), matched by prefix (+ `.dist-info`).
    static let videoPackages = ["torch", "torchvision", "functorch", "torchgen", "sympy", "mpmath", "networkx", "omegaconf", "safetensors",
                                "einops", "huggingface_hub", "hf_xet", "imageio", "yaml", "pyyaml", "antlr4"]

    static func sitePackages(_ rembg: URL) -> URL? {
        let lib = rembg.appendingPathComponent(".venv/lib")
        guard let py = (try? FileManager.default.contentsOfDirectory(atPath: lib.path))?.first(where: { $0.hasPrefix("python3") }) else { return nil }
        return lib.appendingPathComponent(py + "/site-packages")
    }

    static func videoPaths(_ rembg: URL) -> [URL] {
        var out = [rembg.appendingPathComponent("vendor/MatAnyone"), rembg.appendingPathComponent("models/matanyone"),
                   rembg.deletingLastPathComponent().appendingPathComponent("video-site")]  // the Video module added on top of the app package's Python
        if let site = sitePackages(rembg), let names = try? FileManager.default.contentsOfDirectory(atPath: site.path) {
            out += names.filter { n in videoPackages.contains { n.lowercased() == $0 || n.lowercased().hasPrefix($0 + "-") || n.lowercased().hasPrefix($0 + "_") || n.lowercased().hasPrefix($0 + ".") } }
                .map { site.appendingPathComponent($0) }
        }
        return out
    }

    /// Walks the files: call it off the main thread.
    public static func usage(env: Runtime.Env = Runtime.processEnv) -> StorageUsage {
        let home = Runtime.home(env: env), rembg = home.appendingPathComponent("smart-rembg")
        var u = StorageUsage()
        u.filee = SetupRunner.size(of: home.appendingPathComponent("filee"))
        u.photoModel = SetupRunner.size(of: rembg.appendingPathComponent("models/BiRefNet-general.onnx"))
        u.video = videoPaths(rembg).map(SetupRunner.size(of:)).reduce(0, +)
        u.bundled = Runtime.bundled(env: env).map(SetupRunner.size(of:)) ?? 0
        let venv = SetupRunner.size(of: rembg.appendingPathComponent(".venv"))
        let torchPart = sitePackages(rembg).map { s in videoPaths(rembg).filter { $0.path.hasPrefix(s.path) }.map(SetupRunner.size(of:)).reduce(0, +) } ?? 0
        u.engine = max(venv - torchPart, 0)  // the venv minus what counts as video
        return u
    }

    /// Only ever deletes inside the runtime home, and never through a symlink (a developer's `smart-rembg` may link to a repo checkout
    /// with a 3 GB venv: that must survive a click on "Hapus").
    static func guardedRemove(_ urls: [URL], home: URL) throws {
        let fm = FileManager.default, root = home.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let rembg = home.appendingPathComponent("smart-rembg")
        if (try? rembg.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            throw SetupError("Folder smart-rembg di sini adalah tautan ke folder lain (checkout pengembang). Hapus isinya sendiri bila memang mau.")
        }
        for u in urls where fm.fileExists(atPath: u.path) {
            guard u.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root) else { throw SetupError("Menolak menghapus di luar folder PutaranFile: \(u.path)") }
            try fm.removeItem(at: u)
        }
    }

    // MARK: duplicates (an upgrade from v0.2.0 leaves a second copy of what the app package now carries)

    private struct Manifest: Decodable {
        struct Entry: Decodable { var bytes: Int64; var sha256: String }
        var files: [String: Entry]
        var trees: [String: String]?  // folder -> `treeDigest`
    }

    /// SHA256 of the sorted lines `relative/path|size` of every regular file under `dir` (links skipped): "the same release" without hashing 300 MB.
    /// Not counted: `filee.portable` and `data/`, which only a portable (v0.2.0) install has. `scripts/make-manifest.py` writes the same digest for the bundled folder.
    static func treeDigest(_ dir: URL) -> String {
        let root = dir.resolvingSymlinksInPath().path + "/"
        var lines: [String] = []
        for case let u as URL in FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) ?? NSEnumerator() {
            guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            let rel = String(u.resolvingSymlinksInPath().path.dropFirst(root.count))
            if rel != "filee.portable" && !rel.hasPrefix("data/") { lines.append("\(rel)|\(v.fileSize ?? 0)\n") }
        }
        return SHA256.hash(data: Data(lines.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }.joined().utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func manifest(_ bundled: URL) -> Manifest? {
        (try? Data(contentsOf: bundled.appendingPathComponent("manifest.json"))).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
    }

    /// SHA256 of a big file, remembered by path + size + mtime so the startup scan costs one hash per file, not one per launch.
    static func cachedSHA256(_ url: URL, env: Runtime.Env) -> String? {
        let cache = Runtime.home(env: env).appendingPathComponent(".hash-cache.json")
        var known = ((try? Data(contentsOf: cache)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }) ?? [:]
        let a = try? FileManager.default.attributesOfItem(atPath: url.path)
        let key = "\(url.path)|\((a?[.size] as? NSNumber)?.int64Value ?? -1)|\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        if let h = known[key] { return h }
        guard let h = try? SetupRunner.sha256(of: url) else { return nil }
        known = known.filter { !$0.key.hasPrefix(url.path + "|") }
        known[key] = h
        try? JSONEncoder().encode(known).write(to: cache)
        return h
    }

    /// What app data holds that the app package already provides. Walks and hashes files: call it off the main thread. Empty without a bundled runtime.
    public static func duplicates(env: Runtime.Env = Runtime.processEnv) -> [Duplicate] {
        guard let b = Runtime.bundled(env: env), let m = manifest(b) else { return [] }
        let fm = FileManager.default, home = Runtime.home(env: env), rembg = home.appendingPathComponent("smart-rembg")
        var out: [Duplicate] = []
        func same(_ rel: String) -> Bool {  // identical to the bundled file: same relative path, exact size, same SHA256
            guard let e = m.files[rel], SetupRunner.size(of: home.appendingPathComponent(rel)) == e.bytes else { return false }
            return cachedSHA256(home.appendingPathComponent(rel), env: env) == e.sha256
        }
        if same("smart-rembg/models/BiRefNet-general.onnx") {
            let u = rembg.appendingPathComponent("models/BiRefNet-general.onnx"); out.append(Duplicate(path: u, title: "AI Hapus Latar Foto (BiRefNet)", bytes: SetupRunner.size(of: u)))
        }
        if same("smart-rembg/models/matanyone/model.safetensors"), m.files["smart-rembg/models/matanyone/config.json"] != nil {
            let u = rembg.appendingPathComponent("models/matanyone"); out.append(Duplicate(path: u, title: "AI Hapus Latar Video (MatAnyone)", bytes: SetupRunner.size(of: u)))
        }
        if let want = m.trees?["filee"], fm.fileExists(atPath: home.appendingPathComponent("filee").path), treeDigest(home.appendingPathComponent("filee")) == want {  // the same release, file by file
            let u = home.appendingPathComponent("filee"); out.append(Duplicate(path: u, title: "Konverter file (filee)", bytes: SetupRunner.size(of: u)))
        }
        let venv = rembg.appendingPathComponent(".venv")
        if fm.fileExists(atPath: venv.path), let site = sitePackages(rembg) {
            // a v0.2.0 venv is redundant once the app package's own Python has everything the venv had; one with PyTorch is NOT while the package lacks it
            let needs = Setup.engineMarkers(fm.fileExists(atPath: site.appendingPathComponent("torch").path) ? .full : .photo)
            let pkg = b.appendingPathComponent("python/lib/python3.12/site-packages")
            if needs.allSatisfy({ fm.fileExists(atPath: pkg.appendingPathComponent($0).path) }), fm.isExecutableFile(atPath: b.appendingPathComponent("python/bin/python3.12").path) {
                out.append(Duplicate(path: venv, title: "AI Hapus Latar versi lama (venv v0.2.0)", bytes: SetupRunner.size(of: venv)))
            }
        }
        return out
    }

    /// Deletes duplicates, inside the runtime home only. Settings, Recent and the Donut's learned order are not in app data's runtime folders and are never touched.
    public static func removeDuplicates(_ d: [Duplicate], env: Runtime.Env = Runtime.processEnv) throws {
        try guardedRemove(d.map(\.path), home: Runtime.home(env: env))
    }

    /// "Hapus AI Video": PyTorch, MatAnyone and its model. Remove BG for photos keeps working.
    public static func removeVideo(env: Runtime.Env = Runtime.processEnv) throws {
        let home = Runtime.home(env: env)
        try guardedRemove(videoPaths(home.appendingPathComponent("smart-rembg")), home: home)
    }

    /// "Hapus semua AI": the venv, every model and MatAnyone. The small scripts and `filee` stay, so conversions keep working.
    public static func removeAI(env: Runtime.Env = Runtime.processEnv) throws {
        let home = Runtime.home(env: env), r = home.appendingPathComponent("smart-rembg")
        try guardedRemove([".venv", "models", "vendor", ".numba-cache"].map { r.appendingPathComponent($0) } + [Runtime.videoSite(env: env)], home: home)
    }
}
