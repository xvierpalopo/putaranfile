import Foundation

/// What gets installed (First-Run Quick Setup, `PutaranFile --setup --profile`). Raw value = `smart-rembg setup --profile`.
public enum StorageProfile: String, CaseIterable, Codable, Sendable {
    case core, photo, full

    public var title: String {
        switch self { case .core: "Konversi saja"; case .photo: "+ Remove BG Foto"; case .full: "+ Foto & Video" }
    }
    public var detail: String {
        switch self {
        case .core: "Konversi dan Kompres. Tanpa AI, tanpa Python."
        case .photo: "Hapus latar foto dengan BiRefNet. Tanpa PyTorch."
        case .full: "Foto dan video (MatAnyone, PyTorch). Paling besar."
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
        guard vendor == "apple", mode == .auto else { return ["Foto: CPU", "Video: CPU", "Encoder: x264 (CPU)"] }
        // BiRefNet on the CPU provider measured >20x faster than CoreML's (docs/HANDOFF.md); video matting runs on the GPU (mps)
        return ["Foto: CPU (ONNX, lebih cepat dari CoreML)", "Video: GPU Apple (MPS)", "Encoder: VideoToolbox / x264"]
    }
}

/// Disk the PutaranFile runtime uses, and the two things the user can throw away to get it back.
public struct StorageUsage: Equatable, Sendable {
    public var filee: Int64 = 0, photoModel: Int64 = 0, engine: Int64 = 0, video: Int64 = 0
    public var total: Int64 { filee + photoModel + engine + video }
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
        var out = [rembg.appendingPathComponent("vendor/MatAnyone"), rembg.appendingPathComponent("models/matanyone")]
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

    /// "Hapus modul Video": PyTorch, MatAnyone and its model. Remove BG for photos keeps working.
    public static func removeVideo(env: Runtime.Env = Runtime.processEnv) throws {
        let home = Runtime.home(env: env)
        try guardedRemove(videoPaths(home.appendingPathComponent("smart-rembg")), home: home)
    }

    /// "Hapus semua AI": the venv, every model and MatAnyone. The small scripts and `filee` stay, so conversions keep working.
    public static func removeAI(env: Runtime.Env = Runtime.processEnv) throws {
        let home = Runtime.home(env: env), r = home.appendingPathComponent("smart-rembg")
        try guardedRemove([".venv", "models", "vendor", ".numba-cache"].map { r.appendingPathComponent($0) }, home: home)
    }
}
