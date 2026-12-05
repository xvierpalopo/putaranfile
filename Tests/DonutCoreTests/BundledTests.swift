import CryptoKit
import Foundation
import Testing
@testable import DonutCore

/// The app package's runtime (`Resources/bundled`), without the real 2 GB: sparse model files of the exact sizes, scripts that exit 0.
/// `bytes`/`sha` of the manifest are real for the small files, so duplicate detection can be tested with 4 KB "models".
func fakeBundled(_ b: URL, torch: Bool, manifest: [String: Data] = [:]) throws {
    let fm = FileManager.default
    for t in ["bin/ffmpeg", "bin/ffprobe", Filee.relativePath, "python/bin/python3.12", "smart-rembg/smart-rembg"] { try touchExec(b.appendingPathComponent(t)) }
    let site = b.appendingPathComponent("python/lib/python3.12/site-packages")
    for m in Setup.engineMarkers(torch ? .full : .photo) { try fm.createDirectory(at: site.appendingPathComponent(m), withIntermediateDirectories: true) }
    for f in Setup.models(for: torch ? .full : .photo) {
        let u = b.appendingPathComponent("smart-rembg/models/" + f.path)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: u.path, contents: nil)
        let h = try FileHandle(forWritingTo: u); try h.truncate(atOffset: UInt64(f.bytes)); try h.close()
    }
    if torch { try fm.createDirectory(at: b.appendingPathComponent("smart-rembg/vendor/MatAnyone/matanyone"), withIntermediateDirectories: true) }
    var files = [String: String]()
    for (rel, data) in manifest {  // the manifest says what the file is; a sparse stand-in of the real size stays on disk for the readiness checks
        let u = b.appendingPathComponent(rel)
        if !fm.fileExists(atPath: u.path) { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: u) }
        files[rel] = "{\"bytes\": \(data.count), \"sha256\": \"\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())\"}"
    }
    let tree = Storage.treeDigest(b.appendingPathComponent("filee"))
    try "{\"variant\": \"test\", \"files\": {\(files.map { "\"\($0.key)\": \($0.value)" }.joined(separator: ","))}, \"trees\": {\"filee\": \"\(tree)\"}}".write(to: b.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
}

@Suite struct LayeredRuntimeTests {
    @Test func bundledToolsComeBeforeAppDataAndAppDataBeforeTheSystem() throws {
        let d = try tmp("layers"); defer { try? FileManager.default.removeItem(at: d) }
        let home = d.appendingPathComponent("home"), b = d.appendingPathComponent("app")
        try touchExec(home.appendingPathComponent("bin/ffmpeg")); try touchExec(home.appendingPathComponent(Filee.relativePath))
        let env = ["PUTARANFILE_HOME": home.path, "PUTARANFILE_BUNDLED": b.path]
        // no bundled folder yet: app data answers
        #expect(Runtime.ffmpeg(env: env)?.path == home.appendingPathComponent("bin/ffmpeg").path)
        try fakeBundled(b, torch: false)
        #expect(Runtime.ffmpeg(env: env)?.path == b.appendingPathComponent("bin/ffmpeg").path)
        #expect(Sidecar.locateFilee(env: env)?.path == b.appendingPathComponent(Filee.relativePath).path)
        #expect(Sidecar.locate(env: env)?.path == b.appendingPathComponent("smart-rembg/smart-rembg").path)
        let e = Runtime.environment(env: env)
        #expect(e["PATH"]?.hasPrefix(b.path + "/bin:" + home.path + "/bin:/opt/homebrew/bin") == true)
        #expect(e["PUTARANFILE_BUNDLED"] == b.path && e["PUTARANFILE_HOME"] == home.path && e["PYTHONPYCACHEPREFIX"] == home.path + "/.pycache")
    }

    @Test func eachJobGetsTheInterpreterThatHasWhatItNeeds() throws {
        let d = try tmp("engine"); defer { try? FileManager.default.removeItem(at: d) }
        let home = d.appendingPathComponent("home"), b = d.appendingPathComponent("app")
        let env = ["PUTARANFILE_HOME": home.path, "PUTARANFILE_BUNDLED": b.path]
        try fakeBundled(b, torch: false)  // Standard: the photo engine only
        let photo = try #require(Runtime.engine(markers: Setup.engineMarkers(.photo), env: env))
        #expect(photo.bundled && photo.python.path == b.appendingPathComponent("python/bin/python3.12").path)
        #expect(Runtime.engine(markers: Setup.engineMarkers(.full), env: env) == nil)

        // a v0.2.0 venv with PyTorch (upgrade): video uses it, photo still uses the package's Python
        try touchExec(home.appendingPathComponent("smart-rembg/.venv/bin/python"))
        for m in Setup.engineMarkers(.full) { try FileManager.default.createDirectory(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/\(m)"), withIntermediateDirectories: true) }
        #expect(Runtime.engine(markers: Setup.engineMarkers(.photo), env: env)?.bundled == true)
        let video = try #require(Runtime.engine(markers: Setup.engineMarkers(.full), env: env))
        #expect(!video.bundled && video.python.path.hasSuffix("home/smart-rembg/.venv/bin/python"))
        try FileManager.default.removeItem(at: home.appendingPathComponent("smart-rembg/.venv"))

        // the Video module installed beside the package: the package's Python plus its site folder
        try FileManager.default.createDirectory(at: Runtime.videoSite(env: env).appendingPathComponent("torch"), withIntermediateDirectories: true)
        let withModule = try #require(Runtime.engine(markers: Setup.engineMarkers(.full), env: env))
        #expect(withModule.bundled && withModule.site == [Runtime.videoSite(env: env)])
        let e = Runtime.environment(env: env, engine: withModule)
        #expect(e["SMART_REMBG_PYTHON"] == withModule.python.path && e["SMART_REMBG_SITE"] == Runtime.videoSite(env: env).path)
    }

    @Test func standardBundleIsReadyForPhotoAtOnceAndOnlyTheVideoModuleIsMissing() throws {
        let d = try tmp("standard"); defer { try? FileManager.default.removeItem(at: d) }
        let env = ["PUTARANFILE_HOME": d.appendingPathComponent("home").path, "PUTARANFILE_BUNDLED": d.appendingPathComponent("app").path]
        try fakeBundled(d.appendingPathComponent("app"), torch: false)
        for p in [StorageProfile.core, .photo] {
            let st = Setup.status(env: env, profile: p)
            #expect(st.ready && !st.canPrepare && st.items.allSatisfy(\.bundled), "\(p)")  // nothing to download, every row says Bundled
        }
        let full = Setup.status(env: env, profile: .full)
        #expect(!full.ready && !full.ok(.engine) && !full.ok(.models) && full.ok(.filee) && full.ok(.python) && full.canPrepare)
        #expect(full.items.first { $0.part == .engine }?.detail.contains("AI Hapus Latar Video") == true)
        #expect(Setup.installedProfile(env: env) == .photo)
    }

    @Test func fullBundleIsReadyForEverythingWithZeroDownloads() throws {
        let d = try tmp("fullb"); defer { try? FileManager.default.removeItem(at: d) }
        let env = ["PUTARANFILE_HOME": d.appendingPathComponent("home").path, "PUTARANFILE_BUNDLED": d.appendingPathComponent("app").path]
        try fakeBundled(d.appendingPathComponent("app"), torch: true)
        let st = Setup.status(env: env, profile: .full)
        #expect(st.ready && !st.canPrepare && st.items.allSatisfy(\.bundled) && st.items.allSatisfy { $0.detail == "Sudah termasuk di app" })
        #expect(Setup.installedProfile(env: env) == .full)
        #expect(!FileManager.default.fileExists(atPath: d.appendingPathComponent("home").path))  // reading the status wrote nothing
    }

    @Test func aModelInAppDataIsNotDownloadedAgainAndAShortOneIsNotAModel() throws {
        let d = try tmp("reuse"); defer { try? FileManager.default.removeItem(at: d) }
        let home = d.appendingPathComponent("home")
        let env = ["PUTARANFILE_HOME": home.path]  // no bundled layer: v0.2.0 layout
        try fakeHome(home)
        try touchExec(d.appendingPathComponent("sys/ffmpeg")); try touchExec(d.appendingPathComponent("sys/python3.12"))
        let sys = env.merging(["PUTARANFILE_FFMPEG": d.appendingPathComponent("sys/ffmpeg").path, "PUTARANFILE_PYTHON": d.appendingPathComponent("sys/python3.12").path]) { $1 }
        #expect(Setup.status(env: sys, profile: .full).ready)
        #expect(Setup.modelDir(for: "BiRefNet-general.onnx", env: sys)?.path == home.appendingPathComponent("smart-rembg/models").path)
        let h = try FileHandle(forWritingTo: home.appendingPathComponent("smart-rembg/models/matanyone/config.json")); try h.truncate(atOffset: 3); try h.close()
        #expect(Setup.modelDir(for: "matanyone/model.safetensors", env: sys) == nil)  // weights without their config are not usable
    }
}

@Suite struct DuplicateTests {
    private let model = Data(repeating: 7, count: 4096)

    /// v0.2.0 installed in app data, then the user runs a bundled v0.3.0: same model, same filee, a venv the package now covers.
    private func upgradedMac(_ d: URL, bundledTorch: Bool = false, venvTorch: Bool = false, sameModel: Bool = true) throws -> [String: String] {
        let home = d.appendingPathComponent("home"), b = d.appendingPathComponent("app"), fm = FileManager.default
        try fakeBundled(b, torch: bundledTorch, manifest: ["smart-rembg/models/BiRefNet-general.onnx": model])
        try fm.createDirectory(at: home.appendingPathComponent("smart-rembg/models"), withIntermediateDirectories: true)
        try (sameModel ? model : Data(repeating: 1, count: 4096)).write(to: home.appendingPathComponent("smart-rembg/models/BiRefNet-general.onnx"))
        try fm.copyItem(at: b.appendingPathComponent("filee"), to: home.appendingPathComponent("filee"))  // the same release v0.2.0 downloaded...
        try fm.createDirectory(at: home.appendingPathComponent("filee/data"), withIntermediateDirectories: true)  // ...in portable mode: the marker and what filee wrote since
        try Data("x".utf8).write(to: home.appendingPathComponent("filee/filee.portable")); try Data("log".utf8).write(to: home.appendingPathComponent("filee/data/filee.log"))
        try touchExec(home.appendingPathComponent("smart-rembg/.venv/bin/python"))
        for m in Setup.engineMarkers(venvTorch ? .full : .photo) { try fm.createDirectory(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/\(m)"), withIntermediateDirectories: true) }
        try Data("[]".utf8).write(to: home.appendingPathComponent("recent.json"))
        try Data("{\"hasCompletedOnboarding\":true}".utf8).write(to: home.appendingPathComponent("settings.json"))
        return ["PUTARANFILE_HOME": home.path, "PUTARANFILE_BUNDLED": b.path]
    }

    @Test func identicalCopiesAreFoundAndRemovingThemKeepsEverythingWorkingAndAllUserData() throws {
        let d = try tmp("dup"); defer { try? FileManager.default.removeItem(at: d) }
        let env = try upgradedMac(d)
        let found = Storage.duplicates(env: env)
        #expect(Set(found.map(\.title)) == ["AI Hapus Latar Foto (BiRefNet)", "Konverter file (filee)", "AI Hapus Latar versi lama (venv v0.2.0)"])
        #expect(found.allSatisfy { $0.bytes > 0 })
        try Storage.removeDuplicates(found, env: env)
        let home = d.appendingPathComponent("home"), fm = FileManager.default
        #expect(found.allSatisfy { !fm.fileExists(atPath: $0.path.path) })
        #expect(fm.fileExists(atPath: home.appendingPathComponent("recent.json").path) && fm.fileExists(atPath: home.appendingPathComponent("settings.json").path))
        #expect(Setup.status(env: env, profile: .photo).ready)  // the bundled copies carry on
        #expect(Storage.duplicates(env: env).isEmpty)
    }

    @Test func aDifferentFileWithTheSameNameIsNotADuplicate() throws {
        let d = try tmp("dup2"); defer { try? FileManager.default.removeItem(at: d) }
        let env = try upgradedMac(d, sameModel: false)
        #expect(!Storage.duplicates(env: env).contains { $0.title == "AI Hapus Latar Foto (BiRefNet)" })
    }

    @Test func aVenvWithPyTorchSurvivesWhileThePackageHasNoVideoModule() throws {
        let d = try tmp("dup3"); defer { try? FileManager.default.removeItem(at: d) }
        let keep = try upgradedMac(d, bundledTorch: false, venvTorch: true)
        #expect(!Storage.duplicates(env: keep).contains { $0.title.hasPrefix("AI Hapus Latar versi lama") })
        #expect(Runtime.engine(markers: Setup.engineMarkers(.full), env: keep)?.bundled == false)  // and it is what video would run on
        let d2 = try tmp("dup4"); defer { try? FileManager.default.removeItem(at: d2) }
        let covered = try upgradedMac(d2, bundledTorch: true, venvTorch: true)  // the Full package covers it
        #expect(Storage.duplicates(env: covered).contains { $0.title.hasPrefix("AI Hapus Latar versi lama") })
    }

    @Test func aDifferentFileeReleaseIsNotADuplicate() throws {
        let d = try tmp("dup6"); defer { try? FileManager.default.removeItem(at: d) }
        let env = try upgradedMac(d)
        try Data("another release".utf8).write(to: d.appendingPathComponent("home/filee/Filee.app/Contents/MacOS/Filee.dll"))  // one more file than the package's
        #expect(!Storage.duplicates(env: env).contains { $0.title == "Konverter file (filee)" })
    }

    @Test func withoutABundledRuntimeThereIsNothingToDeduplicate() throws {
        let d = try tmp("dup5"); defer { try? FileManager.default.removeItem(at: d) }
        try fakeHome(d.appendingPathComponent("home"))
        #expect(Storage.duplicates(env: ["PUTARANFILE_HOME": d.appendingPathComponent("home").path]).isEmpty)
    }
}

@Suite struct VideoModuleTests {
    /// A Python that "installs" by creating `<--target>/torch`: the runner's contract (build in `video-site.part`, rename on success) without PyPI.
    private func fakePython(_ url: URL, fail: Bool) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let body = fail ? "echo 'ERROR: no matching distribution' 1>&2; exit 1" : "while [ $# -gt 0 ]; do [ \"$1\" = --target ] && t=\"$2\"; shift; done; mkdir -p \"$t/torch\"; exit 0"
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test func theVideoModuleAppearsOnlyAfterPipFinished() async throws {
        let d = try tmp("video"); defer { try? FileManager.default.removeItem(at: d) }
        let env = ["PUTARANFILE_HOME": d.appendingPathComponent("home").path, "PUTARANFILE_BUNDLED": d.appendingPathComponent("app").path]
        try fakeBundled(d.appendingPathComponent("app"), torch: false)
        try "torch-dep==1\nother==2\n".write(to: d.appendingPathComponent("app/smart-rembg/requirements.video.lock.txt"), atomically: true, encoding: .utf8)
        let fm = FileManager.default, runner = SetupRunner(env: env)
        try fm.createDirectory(at: d.appendingPathComponent("home"), withIntermediateDirectories: true)

        try fakePython(d.appendingPathComponent("py/fail"), fail: true)
        await #expect(throws: SetupError.self) { try await runner.installVideoModule(python: d.appendingPathComponent("py/fail")) { _ in } }
        #expect(!fm.fileExists(atPath: Runtime.videoSite(env: env).path))  // a failed install is not a module

        try fakePython(d.appendingPathComponent("py/ok"), fail: false)
        try await runner.installVideoModule(python: d.appendingPathComponent("py/ok")) { _ in }
        #expect(fm.fileExists(atPath: Runtime.videoSite(env: env).appendingPathComponent("torch").path))
        #expect(!fm.fileExists(atPath: d.appendingPathComponent("home/video-site.part").path))
        try Storage.removeVideo(env: env)
        #expect(!fm.fileExists(atPath: Runtime.videoSite(env: env).path))
    }
}

@Suite struct PackagingSyncTests {
    /// The packaging scripts (macOS and Windows) fetch MatAnyone from `scripts/matanyone-files.txt`; the app's Setup from `Setup.matanyoneFiles`. One list.
    @Test func theScriptsAndTheAppFetchTheSameMatAnyoneFiles() throws {
        let txt = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("scripts/matanyone-files.txt")
        let listed = try String(contentsOf: txt, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(listed == Setup.matanyoneFiles)
    }
}

/// Against a runtime really built by `scripts/bundle-runtime.sh`: `PUTARANFILE_REAL_BUNDLED=<dir> swift test --filter RealBundleTests` (CI does it after the build).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PUTARANFILE_REAL_BUNDLED"] != nil)) struct RealBundleTests {
    private var dir: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["PUTARANFILE_REAL_BUNDLED"] ?? "/nonexistent") }

    @Test func theManifestMatchesTheFilesAndTheAppSeesEverythingReady() throws {
        struct M: Decodable { var variant: String; var files: [String: E]; var trees: [String: String]; struct E: Decodable { var bytes: Int64 } }
        let m = try JSONDecoder().decode(M.self, from: Data(contentsOf: dir.appendingPathComponent("manifest.json")))
        #expect(m.trees["filee"] == Storage.treeDigest(dir.appendingPathComponent("filee")), "Python's digest and Swift's must agree")
        for (rel, e) in m.files { #expect(SetupRunner.size(of: dir.appendingPathComponent(rel)) == e.bytes, "\(rel)") }
        let env = ["PUTARANFILE_HOME": NSTemporaryDirectory() + "pf-real-\(UUID().uuidString)", "PUTARANFILE_BUNDLED": dir.path]
        let profile: StorageProfile = m.variant == "full" ? .full : .photo
        let st = Setup.status(env: env, profile: profile)
        #expect(st.ready && st.items.allSatisfy(\.bundled), "\(st)")
        #expect(Setup.downloadBytes(profile: profile, env: env) == 0)
        if profile == .photo { #expect(!Setup.status(env: env, profile: .full).ready) }
    }
}
