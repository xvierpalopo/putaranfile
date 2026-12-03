import Foundation

/// Where the runtime pieces live on THIS Mac. Nothing here is tied to the developer's machine.
///
/// Three layers, always looked up in this order (so nothing is downloaded or kept twice):
///  1. **bundled**: `PutaranFile.app/Contents/Resources/bundled/` (`bin/ffmpeg`, `filee/`, `python/`, `smart-rembg/` with the scripts and the
///     BiRefNet model): the standard and full downloads carry it, a developer build does not.
///  2. **home** (`~/Library/Application Support/PutaranFile`, the "app data"): what the user downloaded in the app (Video module in
///     `video-site/`, MatAnyone) and what a v0.2.0 install left (`filee/`, `smart-rembg/.venv`, `models/`). Same layout as the repo's `tools/`, plus `bin/`.
///  3. the system PATH (Homebrew), only for what neither layer has.
public enum Runtime {
    public typealias Env = [String: String]
    public static var processEnv: Env { ProcessInfo.processInfo.environment }

    /// `PUTARANFILE_HOME` replaces it (tests, checking a "fresh Mac"); that also switches off the repo-`tools/` fallback.
    public static func home(env: Env = processEnv) -> URL {
        if let h = env["PUTARANFILE_HOME"], !h.isEmpty { return URL(fileURLWithPath: h) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PutaranFile")
    }

    /// The runtime inside the app package (`PUTARANFILE_BUNDLED` replaces it, for tests); nil when this build carries none.
    public static func bundled(env: Env = processEnv) -> URL? {
        let u = env["PUTARANFILE_BUNDLED"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL?.appendingPathComponent("bundled")
        var isDir: ObjCBool = false
        return u.flatMap { FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDir) && isDir.boolValue ? $0 : nil }
    }

    /// Where the Video module's Python packages (PyTorch, MatAnyone's dependencies) are installed when the app package carries the photo engine only.
    public static func videoSite(env: Env = processEnv) -> URL { home(env: env).appendingPathComponent("video-site") }

    /// Bundled first, then app data, then Homebrew (Apple Silicon, then Intel): an app opened from Finder has PATH=/usr/bin:/bin:/usr/sbin:/sbin only.
    public static func binDirs(env: Env = processEnv) -> [String] {
        (bundled(env: env).map { [$0.appendingPathComponent("bin").path] } ?? []) + [home(env: env).appendingPathComponent("bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
    }

    /// The Python that runs smart-rembg, and the extra package folders it needs on `PYTHONPATH`.
    public struct EnginePython: Equatable, Sendable {
        public var python: URL
        public var site: [URL]
        public var bundled: Bool
    }

    /// The first interpreter, in layer order, whose packages include every `markers` folder (`onnxruntime`, `torch`...): the bundled Python (plus
    /// the Video module in `video-site`), then a v0.2.0 `.venv` in app data. nil = no engine installed that can do the job.
    public static func engine(markers: [String], env: Env = processEnv) -> EnginePython? {
        let fm = FileManager.default
        func has(_ dirs: [URL]) -> Bool { markers.allSatisfy { m in dirs.contains { fm.fileExists(atPath: $0.appendingPathComponent(m).path) } } }
        var candidates: [(EnginePython, [URL])] = []
        if let b = bundled(env: env) {
            let py = b.appendingPathComponent("python/bin/python3.12"), site = b.appendingPathComponent("python/lib/python3.12/site-packages")
            candidates.append((EnginePython(python: py, site: [videoSite(env: env)], bundled: true), [videoSite(env: env), site]))
        }
        // a v0.2.0 install (venv in app data), then the venv next to the scripts of a developer checkout
        var venvs = [home(env: env).appendingPathComponent("smart-rembg/.venv")]
        if let dev = Sidecar.locate(env: env)?.deletingLastPathComponent().appendingPathComponent(".venv"), !venvs.contains(dev) { venvs.append(dev) }
        for venv in venvs {
            candidates.append((EnginePython(python: venv.appendingPathComponent("bin/python"), site: [], bundled: false), [venv.appendingPathComponent("lib/python3.12/site-packages")]))
        }
        return candidates.first { fm.isExecutableFile(atPath: $0.0.python.path) && has($0.1) }?.0
    }

    /// The environment every external tool gets: the layered PATH (so `filee` finds ffmpeg and the Python wrapper its tools), where the layers
    /// are, and, for smart-rembg, which interpreter to run. Python's bytecode cache goes to app data so the app package is never written to.
    public static func environment(env: Env = processEnv, engine: EnginePython? = nil) -> Env {
        var e = ["PATH": (binDirs(env: env) + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":"),
                 "PUTARANFILE_HOME": home(env: env).path, "PYTHONPYCACHEPREFIX": home(env: env).appendingPathComponent(".pycache").path]
        if let b = bundled(env: env) { e["PUTARANFILE_BUNDLED"] = b.path }
        if let engine {
            e["SMART_REMBG_PYTHON"] = engine.python.path
            let site = engine.site.filter { FileManager.default.fileExists(atPath: $0.path) }
            if !site.isEmpty { e["SMART_REMBG_SITE"] = site.map(\.path).joined(separator: ":") }
        }
        return e
    }

    /// `PUTARANFILE_<NAME>` (a full path) wins; then the bin dirs plus `extra`.
    public static func find(_ name: String, override: String, extra: [String] = [], env: Env = processEnv) -> URL? {
        let fm = FileManager.default
        let candidates = (env[override].map { [$0] } ?? []) + (binDirs(env: env) + extra).map { "\($0)/\(name)" }
        return candidates.first { fm.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// Where Python 3.12 may be: Homebrew (both prefixes, plain and versioned formula) and python.org's installer.
    public static func python(env: Env = processEnv) -> URL? {
        find("python3.12", override: "PUTARANFILE_PYTHON", env: env) ?? [
            "/opt/homebrew/opt/python@3.12/bin/python3.12", "/usr/local/opt/python@3.12/bin/python3.12",
            "/Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12",
        ].first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    public static func ffmpeg(env: Env = processEnv) -> URL? { find("ffmpeg", override: "PUTARANFILE_FFMPEG", env: env) }

    /// What to paste in Terminal for the tools only the user can install (never run by the app). Homebrew itself comes first if absent.
    public static func installCommand(missing: [String], hasBrew: Bool) -> String {
        let brew = "brew install " + missing.joined(separator: " ")
        return hasBrew ? brew : "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\" && \(brew)"
    }

    public static func hasBrew() -> Bool {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Free space where `url` will be written (nearest existing parent), or nil when macOS will not say.
    public static func freeBytes(at url: URL) -> Int64? {
        var d = url
        while !FileManager.default.fileExists(atPath: d.path), d.path != "/" { d.deleteLastPathComponent() }
        return (try? d.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }
}
