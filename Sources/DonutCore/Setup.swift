import CryptoKit
import Foundation

/// First-Run Setup: what a Mac needs before the app can do everything, and the one-button installer for the parts the app may
/// download (`filee`, the Python engine, the AI models). `ffmpeg` and Python 3.12 belong to the user: we show the command.
public enum EnginePart: String, CaseIterable, Sendable {
    case filee, ffmpeg, python, engine, models

    /// The name of the part in `Setup.status` and in the command line tool. The screens list `EngineRow`s instead (by what each does, not by what it is made of).
    public var title: String {
        switch self {
        case .filee: "Konverter file (filee)"; case .ffmpeg: "FFmpeg (video & audio)"; case .python: "Python 3.12 (runtime AI)"
        case .engine: "AI Hapus Latar (program)"; case .models: "AI Hapus Latar (model)"
        }
    }
}

public struct EngineItem: Identifiable, Equatable, Sendable {
    public let part: EnginePart
    public let ok: Bool
    public let title: String
    public let detail: String
    public let fix: String?  // a Terminal command to copy; only for ffmpeg and Python
    public let bundled: Bool  // ready because the app package carries it ("Sudah termasuk di app"), nothing to download
    public var id: EnginePart { part }
}

public struct EngineStatus: Equatable, Sendable {
    public let items: [EngineItem]  // only what the chosen profile needs: `core` has no Python, engine or models row
    public var ready: Bool { items.allSatisfy(\.ok) }
    public func ok(_ p: EnginePart) -> Bool { items.first { $0.part == p }?.ok ?? false }
    private func has(_ p: EnginePart) -> Bool { items.contains { $0.part == p } }
    /// "Siapkan Engine" can do something: filee is missing, or the AI engine / models are and Python 3.12 is there to build the venv.
    public var canPrepare: Bool { !ok(.filee) || (has(.engine) && (!ok(.engine) || !ok(.models)) && ok(.python)) }
}

public struct SetupError: Error, CustomStringConvertible, Sendable {
    public let description: String
    init(_ d: String) { description = d }
}

public enum Setup {
    /// Mirror of `FILES` in `smart_rembg/models.py` (exact sizes: that is how `smart-rembg setup` decides a model is complete).
    static let modelFiles: [(path: String, bytes: Int64)] = [
        ("BiRefNet-general.onnx", 972_666_916), ("matanyone/model.safetensors", 141_199_924), ("matanyone/config.json", 2_898),
    ]
    static let modelBytes = modelFiles.reduce(0) { $0 + $1.bytes }
    /// Same split as `PROFILES` in `smart_rembg/models.py`: photo = BiRefNet only, full = everything.
    static func models(for p: StorageProfile) -> [(path: String, bytes: Int64)] { p == .core ? [] : p == .photo ? Array(modelFiles.prefix(1)) : modelFiles }
    static func modelBytes(_ p: StorageProfile) -> Int64 { models(for: p).reduce(0) { $0 + $1.bytes } }
    /// Pinned next to the lock files: exactly ONE onnxruntime package per venv (macOS: the plain one), PyTorch only for `full`.
    static let onnxruntimePin = "onnxruntime==1.32.0"
    static let torchPins = ["torch==2.7.1", "torchvision==0.22.1"]
    /// MatAnyone (S-Lab License 1.0, non-commercial) is fetched file by file from the authors' repository at this commit, not as an
    /// archive: the repo is ~70 MB of demo videos and images, and only the 57 small files of the `matanyone` package (+ LICENSE) are used.
    static let matanyoneCommit = "e5ddc534c1fff9bb9e54cf476095d29071b7cb4f"
    static let matanyoneFiles = [
        "LICENSE", "matanyone/__init__.py", "matanyone/config/__init__.py", "matanyone/config/data/base.yaml",
        "matanyone/config/data/datasets.yaml", "matanyone/config/eval_matanyone_config.yaml",
        "matanyone/config/hydra/job_logging/custom-no-rank.yaml", "matanyone/config/hydra/job_logging/custom.yaml",
        "matanyone/config/model/base.yaml", "matanyone/config/train_config.yaml", "matanyone/dataset/__init__.py",
        "matanyone/dataset/augmentation.py", "matanyone/dataset/im_dataset.py", "matanyone/dataset/setup_training_data.py",
        "matanyone/dataset/static_dataset.py", "matanyone/dataset/tps.py", "matanyone/dataset/utils.py",
        "matanyone/dataset/vm_dataset.py", "matanyone/dataset/vos_dataset.py", "matanyone/inference/__init__.py",
        "matanyone/inference/image_feature_store.py", "matanyone/inference/inference_core.py",
        "matanyone/inference/kv_memory_store.py", "matanyone/inference/memory_manager.py",
        "matanyone/inference/object_info.py", "matanyone/inference/object_manager.py",
        "matanyone/inference/utils/__init__.py", "matanyone/inference/utils/args_utils.py", "matanyone/model/__init__.py",
        "matanyone/model/aux_modules.py", "matanyone/model/big_modules.py", "matanyone/model/channel_attn.py",
        "matanyone/model/group_modules.py", "matanyone/model/losses.py", "matanyone/model/matanyone.py",
        "matanyone/model/modules.py", "matanyone/model/train_wrapper.py", "matanyone/model/trainer.py",
        "matanyone/model/transformer/__init__.py", "matanyone/model/transformer/object_summarizer.py",
        "matanyone/model/transformer/object_transformer.py", "matanyone/model/transformer/positional_encoding.py",
        "matanyone/model/transformer/transformer_layers.py", "matanyone/model/utils/__init__.py",
        "matanyone/model/utils/memory_utils.py", "matanyone/model/utils/parameter_groups.py",
        "matanyone/model/utils/resnet.py", "matanyone/train.py", "matanyone/utils/__init__.py",
        "matanyone/utils/device.py", "matanyone/utils/get_default_model.py", "matanyone/utils/image_saver.py",
        "matanyone/utils/inference_utils.py", "matanyone/utils/log_integrator.py", "matanyone/utils/logger.py",
        "matanyone/utils/point_features.py", "matanyone/utils/tensor_utils.py", "matanyone/utils/time_estimator.py",
    ]
    /// Folders whose presence says `pip install` got to the end (a cancelled install leaves a venv without them).
    static func engineMarkers(_ p: StorageProfile) -> [String] { ["onnxruntime", "pymatting", "cv2"] + (p == .full ? ["torch"] : []) }

    /// The version the scripts in `home` were copied from; nil outside an installed app.
    static var appVersion: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        return "\(s)+\(b)"
    }

    /// The MatAnyone source: in the app package, else in app data (Setup fetched it), else beside a developer checkout's scripts.
    static func vendorDirs(env: Runtime.Env) -> [URL] {
        (Runtime.bundled(env: env).map { [$0] } ?? []) + [Runtime.home(env: env)] + (Sidecar.locate(env: env).map { [$0.deletingLastPathComponent().deletingLastPathComponent()] } ?? [])
    }

    /// Ready = an interpreter has every marker for `profile` (the bundled Python plus the Video module, or a v0.2.0 venv) and, for video, the MatAnyone source.
    /// `bundled`: the app package alone covers it (no Video module download needed).
    static func engineState(profile: StorageProfile, env: Runtime.Env) -> (ok: Bool, bundled: Bool) {
        let fm = FileManager.default
        let vendor = vendorDirs(env: env).contains { fm.fileExists(atPath: $0.appendingPathComponent("smart-rembg/vendor/MatAnyone/matanyone").path) }
        guard let e = Runtime.engine(markers: engineMarkers(profile), env: env), profile != .full || vendor else { return (false, false) }
        let site = Runtime.bundled(env: env).map { $0.appendingPathComponent("python/lib/python3.12/site-packages") }
        let alone = e.bundled && site.map { s in engineMarkers(profile).allSatisfy { fm.fileExists(atPath: s.appendingPathComponent($0).path) } } == true
        return (true, alone)
    }

    /// Model folders in layer order: the app package, app data, a developer checkout.
    static func modelDirs(env: Runtime.Env) -> [URL] {
        (Runtime.bundled(env: env).map { [$0.appendingPathComponent("smart-rembg/models")] } ?? []) + [Runtime.home(env: env).appendingPathComponent("smart-rembg/models")]
            + (Sidecar.locate(env: env).map { [$0.deletingLastPathComponent().appendingPathComponent("models")] } ?? [])
    }

    /// The layer that holds `path` AND the files it must sit with (MatAnyone's weights and config) at their exact sizes: a short file is not a model.
    static func modelDir(for path: String, env: Runtime.Env) -> URL? {
        let folder = (path as NSString).deletingLastPathComponent
        let group = modelFiles.filter { ($0.path as NSString).deletingLastPathComponent == folder }
        return modelDirs(env: env).first { d in group.allSatisfy { SetupRunner.size(of: d.appendingPathComponent($0.path)) == $0.bytes } }
    }

    static func modelsState(profile: StorageProfile, env: Runtime.Env) -> (ok: Bool, bundled: Bool) {
        let dirs = models(for: profile).map { modelDir(for: $0.path, env: env) }
        let app = Runtime.bundled(env: env)?.appendingPathComponent("smart-rembg/models").path
        return (dirs.allSatisfy { $0 != nil }, app != nil && dirs.allSatisfy { $0?.path == app })
    }

    /// The biggest profile whose pieces are all on disk (nil when not even `filee` is). Lets a Mac set up before profiles existed start on its real one.
    public static func installedProfile(env: Runtime.Env = Runtime.processEnv) -> StorageProfile? {
        StorageProfile.allCases.reversed().first { p in
            let st = status(env: env, profile: p)
            return st.ok(.filee) && (!p.needsPython || (st.ok(.engine) && st.ok(.models)))
        }
    }

    /// What `profile` still has to download: nothing when the app package (or an earlier install) already covers it.
    public static func downloadBytes(profile: StorageProfile, env: Runtime.Env = Runtime.processEnv) -> Int64 {
        let st = status(env: env, profile: profile)
        return (st.ok(.filee) ? 0 : 143_000_000) + aiDownloadBytes(profile: profile, status: st, env: env)
    }

    /// The AI part of `downloadBytes`: the program (Python packages, PyTorch for video) and the models; nothing for `core`.
    static func aiDownloadBytes(profile: StorageProfile, status st: EngineStatus, env: Runtime.Env) -> Int64 {
        guard profile.needsPython else { return 0 }
        var n: Int64 = 0
        // measured: the Video module on top of the app package's Python is 419 MiB (video-site) + 145 MB (MatAnyone); a full install into a venv is 1,4 GB
        if !st.ok(.engine) { n += profile == .full ? (Runtime.bundled(env: env) != nil ? 440_000_000 : 1_350_000_000) : 400_000_000 }
        return n + models(for: profile).filter { modelDir(for: $0.path, env: env) == nil }.reduce(0) { $0 + $1.bytes }
    }

    public static func status(env: Runtime.Env = Runtime.processEnv, profile: StorageProfile = .full) -> EngineStatus {
        let fm = FileManager.default, bundled = Runtime.bundled(env: env)
        func inApp(_ u: URL?) -> Bool { u != nil && bundled != nil && u!.path.hasPrefix(bundled!.path + "/") }
        let filee = Sidecar.locateFilee(env: env), ffmpeg = Runtime.ffmpeg(env: env)
        let appPython = bundled?.appendingPathComponent("python/bin/python3.12").path
        let python = (appPython.flatMap { fm.isExecutableFile(atPath: $0) ? URL(fileURLWithPath: $0) : nil }) ?? Runtime.python(env: env)
        let missingSystem = [ffmpeg == nil ? "ffmpeg" : nil, python == nil ? "python@3.12" : nil].compactMap { $0 }
        let how = missingSystem.isEmpty ? nil : Runtime.installCommand(missing: missingSystem, hasBrew: Runtime.hasBrew())
        func item(_ p: EnginePart, _ ok: Bool, _ title: String, _ yes: String, _ no: String, fix: String? = nil, bundled: Bool = false) -> EngineItem {
            EngineItem(part: p, ok: ok, title: title, detail: ok ? (bundled ? "Sudah termasuk di app" : yes) : no, fix: ok ? nil : fix, bundled: ok && bundled)
        }
        let full = profile == .full, eng = engineState(profile: profile, env: env), mod = modelsState(profile: profile, env: env)
        var items = [
            item(.filee, filee != nil, EnginePart.filee.title, "Terpasang", "Belum terpasang · unduh ±143 MB", bundled: inApp(filee)),
            item(.ffmpeg, ffmpeg != nil, EnginePart.ffmpeg.title, ffmpeg?.deletingLastPathComponent().path ?? "", "Untuk video, audio, dan Kompres. Pasang lewat Terminal:", fix: how, bundled: inApp(ffmpeg)),
        ]
        if profile.needsPython {
            let video = appPython != nil && fm.isExecutableFile(atPath: appPython!)  // the app carries Python: only the Video module can be missing
            items += [
                item(.python, python != nil, EnginePart.python.title, python?.deletingLastPathComponent().path ?? "", "Dipakai AI Hapus Latar. Pasang lewat Terminal:", fix: how, bundled: inApp(python)),
                item(.engine, eng.ok, EnginePart.engine.title, "Terpasang", video ? "AI Hapus Latar Video belum terpasang · unduh ±0,6 GB (PyTorch, MatAnyone)" : full ? "Belum terpasang · unduh ±1,4 GB (termasuk PyTorch)" : "Belum terpasang · unduh ±0,4 GB", bundled: eng.bundled),
                item(.models, mod.ok, EnginePart.models.title, full ? "BiRefNet dan MatAnyone" : "BiRefNet", full ? "Belum terpasang · unduh ±1,1 GB (BiRefNet, MatAnyone)" : "Belum terpasang · unduh ±1,0 GB (BiRefNet)", bundled: mod.bundled),
            ]
        }
        return EngineStatus(items: items)
    }
}

/// Installs what `Setup.status` reports missing under `Runtime.home`. Idempotent: every step checks first, so a cancelled or failed
/// run is simply run again (downloads resume). Every external program runs through `ProcessRunner`: cancel kills the whole
/// process group, nothing outlives it, and no half-installed piece is ever reported as ready (filee appears only after its SHA256 matched).
public final class SetupRunner: @unchecked Sendable {
    public struct Source: Sendable {
        public var fileeURL: String, fileeSHA256: String, fileeBytes: Int64
        public var matanyoneBase: String  // raw file URL prefix; a path from `Setup.matanyoneFiles` is appended
        /// Folder with `smart-rembg`, `smart_rembg/` and the `requirements.*.lock.txt` files: `Resources/bundled/smart-rembg` (or `Resources/smart-rembg` in an old build).
        public var scripts: URL?

        public static var standard: Source {
            Source(fileeURL: "https://github.com/KnifeLemon/Filee/releases/download/v2.5.0/Filee-2.5.0-osx-arm64.tar.gz",
                   fileeSHA256: "2944268a50470c0e0e262102440ccfa5cbeae683f46c7003758ba52325952bdc", fileeBytes: 142_827_259,
                   matanyoneBase: "https://raw.githubusercontent.com/pq-yang/MatAnyone/\(Setup.matanyoneCommit)",
                   scripts: Runtime.bundled()?.appendingPathComponent("smart-rembg") ?? Bundle.main.resourceURL?.appendingPathComponent("smart-rembg"))
        }
    }

    public typealias Report = @Sendable (Double, String) -> Void
    public let env: Runtime.Env
    let source: Source
    let home: URL
    private var rembg: URL { home.appendingPathComponent("smart-rembg") }
    private var downloads: URL { home.appendingPathComponent(".downloads") }

    public init(env: Runtime.Env = Runtime.processEnv, source: Source = .standard) {
        self.env = env; self.source = source; self.home = Runtime.home(env: env)
    }

    // MARK: scripts (small, copied out of the app bundle so the venv, models and vendor sit next to them)

    /// Copies the bundled Python scripts into `home/smart-rembg`. Never writes through a symlink (a developer's linked checkout).
    public func syncScripts() throws {
        let fm = FileManager.default
        guard let src = source.scripts, fm.fileExists(atPath: src.appendingPathComponent("smart_rembg").path) else {
            throw SetupError("File AI tidak ikut terpasang di app ini. Unduh ulang app-nya (atau bangun ulang dengan scripts/bundle.sh).")
        }
        if (try? rembg.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { return }
        try fm.createDirectory(at: rembg, withIntermediateDirectories: true)
        for name in ["smart-rembg", "smart_rembg", "requirements.photo.lock.txt", "requirements.video.lock.txt"] {
            let to = rembg.appendingPathComponent(name)
            if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
            try fm.copyItem(at: src.appendingPathComponent(name), to: to)
        }
        let caches = (fm.enumerator(at: rembg.appendingPathComponent("smart_rembg"), includingPropertiesForKeys: nil)?.allObjects ?? [])
            .compactMap { $0 as? URL }.filter { $0.lastPathComponent == "__pycache__" }
        caches.forEach { try? fm.removeItem(at: $0) }
        try Setup.appVersion?.write(to: rembg.appendingPathComponent(".putaranfile-version"), atomically: true, encoding: .utf8)
    }

    /// At launch: an updated app brings newer scripts, so refresh the copy (only when one exists and is from another version).
    public func syncIfStale() {
        guard Runtime.bundled(env: env) == nil, let v = Setup.appVersion, FileManager.default.fileExists(atPath: rembg.appendingPathComponent("smart-rembg").path),
              (try? String(contentsOf: rembg.appendingPathComponent(".putaranfile-version"), encoding: .utf8)) != v else { return }
        try? syncScripts()
    }

    // MARK: the run

    public func run(profile: StorageProfile = .full, report: @escaping Report) async throws {
        let st = Setup.status(env: env, profile: profile), python = profile.needsPython
        let appPython = Runtime.bundled(env: env).map { $0.appendingPathComponent("python/bin/python3.12") }.flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }
        var need: Int64 = 0
        if !st.ok(.filee) { need += 500_000_000 }
        if python, !st.ok(.engine) { need += appPython != nil ? 500_000_000 : profile == .full ? 1_400_000_000 : 700_000_000 }
        if python { need += Setup.models(for: profile).filter { Setup.modelDir(for: $0.path, env: env) == nil }.reduce(0) { $0 + $1.bytes } }  // only what no layer has yet
        if let free = Runtime.freeBytes(at: home), free < need + 500_000_000 {
            let gb = { (b: Int64) in String(format: "%.1f", Double(b) / 1e9) }
            throw SetupError("Ruang disk kurang: butuh ±\(gb(need + 500_000_000)) GB, tersedia \(gb(free)) GB.")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        func span(_ a: Double, _ b: Double, _ label: String) -> @Sendable (Double) -> Void { { report(a + (b - a) * min(max($0, 0), 1), label) } }

        report(0, "Memeriksa")
        if !st.ok(.filee) { try await installFilee(span(0, 0.12, "Mengunduh konverter file")) }
        if python, !st.ok(.engine) {
            if let py = appPython {
                // the app package carries the photo engine: only the Video module (PyTorch, MatAnyone) is added, into app data
                guard Runtime.engine(markers: Setup.engineMarkers(.photo), env: env)?.bundled == true else { throw SetupError("File AI di dalam app ini tidak lengkap. Unduh ulang app-nya.") }
                report(0.13, "Mengunduh AI Video (MatAnyone)"); try await installMatAnyone()
                try await installVideoModule(python: py, span(0.16, 0.60, "Memasang AI Video (PyTorch)"))
            } else {
                guard let py = Runtime.python(env: env) else { throw SetupError("Python 3.12 belum ada. Pasang dulu (lihat perintah di atas).") }
                report(0.12, "Menyiapkan file AI")
                try syncScripts()
                if profile == .full { report(0.13, "Mengunduh AI Video (MatAnyone)"); try await installMatAnyone() }
                let venv = rembg.appendingPathComponent(".venv")
                if !fm.isExecutableFile(atPath: venv.appendingPathComponent("bin/python").path) {
                    report(0.14, "Menyiapkan Python untuk AI")
                    try check(try await exec(py.path, ["-P", "-m", "venv", venv.path]), "Gagal menyiapkan Python untuk AI")
                }
                try await pipInstall(venv: venv, profile: profile, span(0.16, 0.60, "Memasang AI Foto"))
            }
        }
        if python, !Setup.status(env: env, profile: profile).ok(.models) {
            guard let launcher = Sidecar.locate(env: env), let engine = Runtime.engine(markers: Setup.engineMarkers(.photo), env: env) else { throw SetupError("AI Hapus Latar belum siap, jadi modelnya belum bisa diunduh.") }
            let p = span(0.60, 0.97, "Mengunduh model AI Hapus Latar")
            try check(try await exec(launcher.path, ["setup", "--profile", profile.rawValue], engine: engine,
                                     watch: (Runtime.home(env: env).appendingPathComponent("smart-rembg/models"), Setup.modelBytes(profile)), progress: p), "Gagal mengunduh model AI")
        }
        if python, Runtime.ffmpeg(env: env) != nil, Setup.status(env: env, profile: profile).ok(.engine), let launcher = Sidecar.locate(env: env) {
            report(0.97, "Memeriksa AI Hapus Latar")
            let o = try await exec(launcher.path, ["doctor", "--profile", profile.rawValue], engine: Runtime.engine(markers: Setup.engineMarkers(profile), env: env))
            for line in o.stdout.split(separator: "\n") {
                if case .doctor(let ok, let missing)? = JobEvent.decode(line: String(line)), !ok { throw SetupError("Pemeriksaan AI gagal: " + missing.joined(separator: ", ")) }
            }
        }
        try? fm.removeItem(at: downloads)
        report(1, "Selesai")
    }

    // MARK: steps

    func installFilee(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let part = downloads.appendingPathComponent("filee.tar.gz.part"), stage = downloads.appendingPathComponent("filee-x")
        if Self.size(of: part) != source.fileeBytes {  // resumes a cancelled download (-C -)
            let o = try await exec("/usr/bin/curl", ["-fL", "-sS", "--retry", "3", "--retry-delay", "2", "--connect-timeout", "20", "-C", "-", "-o", part.path, source.fileeURL],
                                   watch: (part, source.fileeBytes), progress: progress)
            try check(o, "Gagal mengunduh konverter file")
        }
        guard try Self.sha256(of: part) == source.fileeSHA256 else {
            try? fm.removeItem(at: part)
            throw SetupError("filee: SHA256 tidak cocok. Unduhan dibuang, coba lagi.")
        }
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        // the release also carries install.sh/uninstall.sh (system-wide installer): never extracted, never run
        try check(try await exec("/usr/bin/tar", ["-xzf", part.path, "-C", stage.path, "--strip-components", "1", "--exclude", "*/install.sh", "--exclude", "*/uninstall.sh"]), "Gagal membuka konverter file")
        guard fm.isExecutableFile(atPath: stage.appendingPathComponent("Filee.app/Contents/MacOS/filee-cli").path) else { throw SetupError("filee: isi arsip tidak seperti yang diharapkan.") }
        let dest = home.appendingPathComponent("filee")
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: stage, to: dest)
        try? fm.removeItem(at: part)
        // a Filee.app in a user folder registers itself as a Services provider ("Convert with Filee") and would start its own GUI
        let lsr = Process()
        lsr.executableURL = URL(fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")
        lsr.arguments = ["-u", dest.appendingPathComponent("Filee.app").path]
        lsr.standardOutput = FileHandle.nullDevice; lsr.standardError = FileHandle.nullDevice
        try? lsr.run(); lsr.waitUntilExit()
    }

    func installMatAnyone() async throws {
        let fm = FileManager.default
        let vendor = rembg.appendingPathComponent("vendor/MatAnyone")
        if fm.fileExists(atPath: vendor.appendingPathComponent("matanyone").path) { return }
        let stage = downloads.appendingPathComponent("matanyone-x"), cfg = downloads.appendingPathComponent("matanyone.curl")
        guard !stage.path.contains("\"") && !stage.path.contains("\\") else { throw SetupError("Folder data tidak boleh mengandung tanda kutip atau backslash.") }
        try? fm.removeItem(at: stage)
        // one curl, one config file: every file of the pinned commit, written into the staging folder
        let config = Setup.matanyoneFiles.map { "url = \"\(source.matanyoneBase)/\($0)\"\noutput = \"\(stage.path)/\($0)\"" }.joined(separator: "\n")
        try config.write(to: cfg, atomically: true, encoding: .utf8)
        try check(try await exec("/usr/bin/curl", ["-fL", "-sS", "--retry", "3", "--connect-timeout", "20", "--create-dirs", "-K", cfg.path]), "Gagal mengunduh AI Video (MatAnyone)")
        guard Setup.matanyoneFiles.allSatisfy({ fm.fileExists(atPath: stage.appendingPathComponent($0).path) }) else { throw SetupError("Ada file AI Video yang tidak terunduh. Coba lagi.") }
        try fm.createDirectory(at: vendor.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: vendor.path) { try fm.removeItem(at: vendor) }
        try fm.moveItem(at: stage, to: vendor)
        try? fm.removeItem(at: cfg)
    }

    /// PyTorch and MatAnyone's dependencies into `video-site` (app data) with the Python of the app package. Built in `video-site.part` and renamed
    /// when pip finished, so a cancelled install never leaves a folder that looks complete (the engine check looks for `torch` in it).
    func installVideoModule(python: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default, site = Runtime.videoSite(env: env), part = site.deletingLastPathComponent().appendingPathComponent("video-site.part")
        let lock = (Runtime.bundled(env: env)?.appendingPathComponent("smart-rembg") ?? rembg).appendingPathComponent("requirements.video.lock.txt")
        let total = ((try? String(contentsOf: lock, encoding: .utf8)) ?? "").split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }.count + Setup.torchPins.count
        guard total > Setup.torchPins.count else { throw SetupError("requirements.video.lock.txt kosong atau tidak ada.") }
        try? fm.removeItem(at: part)
        let seen = Counter()
        let lines: @Sendable (String) -> Void = { line in
            if line.hasPrefix("Collecting ") { progress(0.10 * min(Double(seen.next("c")) / Double(total), 1)) }
            else if line.hasPrefix("Downloading "), !line.contains(".metadata") { progress(0.10 + 0.80 * min(Double(seen.next("d")) / Double(total), 1)) }
            else if line.hasPrefix("Installing collected") { progress(0.93) }
        }
        func pip(_ args: [String]) async throws -> ProcessOutcome {
            try await exec("/bin/sh", ["-c", "exec \"$@\" 1>&2", "sh", python.path, "-P", "-m", "pip", "install", "--no-cache-dir", "--disable-pip-version-check", "--progress-bar", "off", "--target", part.path] + args,
                           lines: lines, progress: progress)
        }
        // the video lock plus the photo lock (already in the package) hold every dependency of MatAnyone and of PyTorch (compared against what pip resolves),
        // so nothing is resolved here: numpy and Pillow are not installed a second time and cannot shadow the package's pinned ones with another version
        try check(try await pip(["--no-deps", "-r", lock.path]), "Gagal memasang AI Video (pip)")
        try check(try await pip(["--no-deps"] + Setup.torchPins), "Gagal memasang PyTorch (pip)")
        if fm.fileExists(atPath: site.path) { try fm.removeItem(at: site) }
        try fm.moveItem(at: part, to: site)
    }

    private func pipInstall(venv: URL, profile: StorageProfile, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        // photo = the shared lock + ONE onnxruntime; full adds MatAnyone's lock and PyTorch. --no-cache-dir: pip keeps no copy of the wheels
        var locks = [rembg.appendingPathComponent("requirements.photo.lock.txt")], extra = [Setup.onnxruntimePin]
        if profile == .full { locks.append(rembg.appendingPathComponent("requirements.video.lock.txt")); extra += Setup.torchPins }
        let total = locks.flatMap { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty } }.count + extra.count
        guard total > extra.count else { throw SetupError("requirements.*.lock.txt kosong atau tidak ada.") }
        let seen = Counter()
        // pip prints "Collecting <pkg>" for every pin first (metadata only, fast), then "Downloading <wheel>" while it fetches them
        // (the indented "Downloading <pkg>.metadata" lines are not downloads), then "Installing collected packages" for the unpack
        let o = try await exec("/bin/sh", ["-c", "exec \"$@\" 1>&2", "sh", venv.appendingPathComponent("bin/python").path, "-P", "-m", "pip", "install",
                                           "--no-cache-dir", "--disable-pip-version-check", "--progress-bar", "off"] + locks.flatMap { ["-r", $0.path] } + extra,
                               lines: { line in
                                   if line.hasPrefix("Collecting ") { progress(0.10 * min(Double(seen.next("c")) / Double(total), 1)) }
                                   else if line.hasPrefix("Downloading "), !line.contains(".metadata") { progress(0.10 + 0.80 * min(Double(seen.next("d")) / Double(total), 1)) }
                                   else if line.hasPrefix("Installing collected") { progress(0.93) }
                               }, progress: progress)
        try check(o, "Gagal memasang AI Foto (pip)")
    }

    // MARK: plumbing

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = [String: Int]()
        func next(_ key: String) -> Int { lock.lock(); defer { lock.unlock() }; n[key, default: 0] += 1; return n[key]! }
    }

    /// One external program, cancellable. `watch`: a file or folder whose growing size is the progress (curl, smart-rembg setup).
    private func exec(_ exe: String, _ args: [String], engine: Runtime.EnginePython? = nil, watch: (url: URL, total: Int64)? = nil, lines: (@Sendable (String) -> Void)? = nil,
                      progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ProcessOutcome {
        let runner = ProcessRunner(executable: exe, arguments: args, environment: Runtime.environment(env: env, engine: engine), captureStdout: true,
                                   stderrEvents: { lines?($0); return nil })
        let poller = watch.map { w in
            Task { while !Task.isCancelled { progress(Double(Self.size(of: w.url)) / Double(w.total)); try? await Task.sleep(nanoseconds: 400_000_000) } }
        }
        defer { poller?.cancel() }
        let outcome: ProcessOutcome
        do { outcome = try await withTaskCancellationHandler { try await runner.run { _ in } } onCancel: { runner.cancel() } }
        catch { throw SetupError("\(error)") }
        if outcome.cancelled || Task.isCancelled { throw CancellationError() }
        return outcome
    }

    private func check(_ o: ProcessOutcome, _ what: String) throws {
        guard o.exitCode == 0 else {
            let why = o.stderrTail.split(separator: "\n").last.map(String.init) ?? "kode \(o.exitCode.map(String.init) ?? "sinyal")"
            throw SetupError("\(what): \(why)")
        }
    }

    /// Bytes of a file, or of everything under a folder; 0 when it is not there (yet).
    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return ((try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
        return (fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }
            .reduce(0) { $0 + Int64($1) }) ?? 0
    }

    static func sha256(of url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try h.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// What the Popover shows and drives.
@MainActor
public final class EngineSetup: ObservableObject {
    public enum Phase: Equatable { case idle, running(Double, String), failed(String), cancelled }

    @Published public private(set) var status: EngineStatus
    @Published public private(set) var phase = Phase.idle
    private let runner: SetupRunner
    private var task: Task<Void, Never>?
    public private(set) var profile: StorageProfile

    public init(runner: SetupRunner = SetupRunner(), profile: StorageProfile = .full) {
        self.runner = runner; self.profile = profile
        status = Setup.status(env: runner.env, profile: profile)
    }

    public var isRunning: Bool { task != nil }
    /// What the status table shows: five rows by function (`Setup.rows`), for the chosen pack.
    public var rows: [EngineRow] { Setup.rows(status: status, profile: profile, env: runner.env) }

    public func refresh(profile: StorageProfile? = nil) {
        if let profile { self.profile = profile }
        if task == nil { status = Setup.status(env: runner.env, profile: self.profile) }
    }

    /// `profile` picks what is installed (and what `status` checks); `refresh(profile:)` re-reads it after the user chose another one.
    public func start(profile: StorageProfile = .full) {
        guard task == nil else { return }
        self.profile = profile
        phase = .running(0, "Memulai")
        task = Task {
            do {
                try await runner.run(profile: profile) { p, label in DispatchQueue.main.async { MainActor.assumeIsolated { self.progress(p, label) } } }
                phase = .idle
            } catch is CancellationError { phase = .cancelled } catch { phase = .failed("\(error)") }
            task = nil
            status = Setup.status(env: runner.env, profile: profile)
        }
    }

    public func cancel() {
        guard task != nil, case .running(let p, _) = phase else { return }
        phase = .running(p, "Membatalkan")
        task?.cancel()
    }

    private func progress(_ p: Double, _ label: String) {
        guard task != nil, case .running(let old, let was) = phase, was != "Membatalkan" else { return }
        phase = .running(max(p, old), label)
    }
}
