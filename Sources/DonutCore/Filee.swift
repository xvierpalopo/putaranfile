import Foundation

/// The official `filee` CLI (KnifeLemon/Filee), used as-is. It prints one JSON document at the end, not events.
public enum Filee {
    public static let relativePath = "filee/Filee.app/Contents/MacOS/filee-cli"

    /// `filee` leaves a half-written file behind when it is killed (verified: cancel mid-conversion leaves `<name>.webm`).
    /// So it writes into this hidden folder next to the destination; only a finished result is moved out, and the folder always goes.
    public static let stagingPrefix = ".putaranfile-"

    public static func stagingDir(for job: Job, destination: URL) -> URL {
        destination.appendingPathComponent(stagingPrefix + job.id.uuidString.prefix(8))
    }

    /// Moves finished outputs from `staging` into `destination` as `name.ext`, `name (2).ext`, … (never replaces anything),
    /// then deletes `staging`. Returns the new paths; `error` is set if some output could not be moved.
    @discardableResult
    public static func promote(_ outputs: [String], from staging: URL, to destination: URL) -> (moved: [String], error: String?) {
        let fm = FileManager.default
        var moved: [String] = [], problem: String?
        for o in outputs {
            let src = URL(fileURLWithPath: o)
            guard src.deletingLastPathComponent().standardizedFileURL.path == staging.standardizedFileURL.path
                    || src.standardizedFileURL.path.hasPrefix(staging.standardizedFileURL.path + "/") else { problem = problem ?? "Hasil di luar folder kerja: \(o)"; continue }
            let base = src.deletingPathExtension().lastPathComponent, ext = src.pathExtension
            var n = 1, dst: URL
            repeat {
                dst = destination.appendingPathComponent(n == 1 ? src.lastPathComponent : "\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)"))
                n += 1
            } while fm.fileExists(atPath: dst.path)
            do { try fm.moveItem(at: src, to: dst); moved.append(dst.path) } catch { problem = problem ?? "\(src.lastPathComponent): \(error.localizedDescription)" }
        }
        discard(staging)
        return (moved, problem)
    }

    /// Removes a staging folder, and only a staging folder.
    public static func discard(_ staging: URL) {
        if staging.lastPathComponent.hasPrefix(stagingPrefix) { try? FileManager.default.removeItem(at: staging) }
    }

    private struct Wire: Decodable {
        struct File: Decodable { var source: String?; var state: String?; var outputs: [String]?; var error: String? }
        var files: [File]?
    }

    /// The Job's outcome from `filee --json` stdout. The exit code is not trusted: `state` and `outputs` decide.
    /// nil when there is no JSON document at all (the caller then reports stderr).
    public static func event(stdout: String) -> JobEvent? {
        guard let a = stdout.firstIndex(of: "{"), let b = stdout.lastIndex(of: "}"), a < b,
              let w = try? JSONDecoder().decode(Wire.self, from: Data(stdout[a...b].utf8)) else { return nil }
        let files = w.files ?? []
        let outputs = files.filter { $0.state == "done" }.flatMap { $0.outputs ?? [] }
        if !outputs.isEmpty { return .done(outputs: outputs, elapsedS: 0) }
        let why = files.compactMap(\.error).first ?? files.first?.state.map { "Hasil: \($0)" } ?? "Tidak ada file yang dikonversi."
        return .error(code: "E_CONVERT", message: why)
    }
}
