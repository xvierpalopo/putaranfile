import Foundation

/// Where the runtime pieces live on THIS Mac. Nothing here is tied to the developer's machine.
///
/// `home` (`~/Library/Application Support/PutaranFile`) has the same layout as the repo's `tools/` folder, plus `bin/`:
/// `filee/`, `smart-rembg/` (scripts copied out of the app bundle, `.venv`, `models/`, `vendor/`) and `bin/` (optional
/// `ffmpeg`/`python3.12` links). The app bundle itself only carries the small Python scripts.
public enum Runtime {
    public typealias Env = [String: String]
    public static var processEnv: Env { ProcessInfo.processInfo.environment }

    /// `PUTARANFILE_HOME` replaces it (tests, checking a "fresh Mac"); that also switches off the repo-`tools/` fallback.
    public static func home(env: Env = processEnv) -> URL {
        if let h = env["PUTARANFILE_HOME"], !h.isEmpty { return URL(fileURLWithPath: h) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PutaranFile")
    }

    /// Homebrew first (Apple Silicon, then Intel): an app opened from Finder has PATH=/usr/bin:/bin:/usr/sbin:/sbin only.
    public static func binDirs(env: Env = processEnv) -> [String] {
        [home(env: env).appendingPathComponent("bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
    }

    /// The environment every external tool gets, so `filee` finds ffmpeg and the Python wrapper finds its tools too.
    public static func environment(env: Env = processEnv) -> Env {
        ["PATH": (binDirs(env: env) + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")]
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
