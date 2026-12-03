import Foundation
import Testing
@testable import DonutCore

func tmp(_ name: String) throws -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("pf-setup-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private func sh(_ args: [String]) throws {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = args
    try p.run(); p.waitUntilExit()
    #expect(p.terminationStatus == 0, "\(args)")
}

func touchExec(_ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

/// A complete runtime home without the real 2 GB: sparse model files of the exact sizes, a fake venv python, fake filee.
func fakeHome(_ home: URL) throws {
    let fm = FileManager.default
    try touchExec(home.appendingPathComponent("filee/Filee.app/Contents/MacOS/filee-cli"))
    try touchExec(home.appendingPathComponent("smart-rembg/smart-rembg"))
    try touchExec(home.appendingPathComponent("smart-rembg/.venv/bin/python"))
    for m in Setup.engineMarkers(.full) { try fm.createDirectory(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/\(m)"), withIntermediateDirectories: true) }
    try fm.createDirectory(at: home.appendingPathComponent("smart-rembg/vendor/MatAnyone/matanyone"), withIntermediateDirectories: true)
    for f in Setup.modelFiles {
        let u = home.appendingPathComponent("smart-rembg/models/" + f.path)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: u.path, contents: nil)
        let h = try FileHandle(forWritingTo: u); try h.truncate(atOffset: UInt64(f.bytes)); try h.close()
    }
}

@Suite struct PortableRuntimeTests {
    @Test func finderLaunchPathHasHomebrewAndTheRuntimeBin() {
        let e = Runtime.environment(env: ["PATH": "/usr/bin:/bin", "PUTARANFILE_HOME": "/x"])
        #expect(e["PATH"] == "/x/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
        // no PATH at all: still usable
        #expect(Runtime.environment(env: [:])["PATH"]?.hasSuffix(":/usr/bin:/bin:/usr/sbin:/sbin") == true)
    }

    @Test func homeDefaultsToApplicationSupportAndCanBeOverridden() {
        #expect(Runtime.home(env: [:]).path.hasSuffix("/Library/Application Support/PutaranFile"))
        #expect(Runtime.home(env: ["PUTARANFILE_HOME": "/somewhere"]).path == "/somewhere")
    }

    @Test func installCommandsAreCopyable() {
        #expect(Runtime.installCommand(missing: ["ffmpeg", "python@3.12"], hasBrew: true) == "brew install ffmpeg python@3.12")
        let noBrew = Runtime.installCommand(missing: ["ffmpeg"], hasBrew: false)
        #expect(noBrew.hasPrefix("/bin/bash -c") && noBrew.hasSuffix("&& brew install ffmpeg"))
    }

    @Test func toolsFoundInRuntimeBinOrByOverride() throws {
        let home = try tmp("bin"); defer { try? FileManager.default.removeItem(at: home) }
        try touchExec(home.appendingPathComponent("bin/ffmpeg"))
        #expect(Runtime.ffmpeg(env: ["PUTARANFILE_HOME": home.path])?.path == home.appendingPathComponent("bin/ffmpeg").path)
        let fake = home.appendingPathComponent("elsewhere/ffmpeg"); try touchExec(fake)
        #expect(Runtime.ffmpeg(env: ["PUTARANFILE_HOME": "/nonexistent", "PUTARANFILE_FFMPEG": fake.path])?.path == fake.path)
    }
}

@Suite struct EngineStatusTests {
    @Test func freshHomeIsMissingEverythingDownloadableAndIgnoresTheRepoTools() throws {
        let home = try tmp("fresh"); defer { try? FileManager.default.removeItem(at: home) }
        let env = ["PUTARANFILE_HOME": home.path]
        #expect(Sidecar.locate(env: env) == nil && Sidecar.locateFilee(env: env) == nil)
        let st = Setup.status(env: env)
        #expect(!st.ok(.filee) && !st.ok(.engine) && !st.ok(.models) && !st.ready)
        #expect(st.items.map(\.part) == EnginePart.allCases)
        // a missing system tool carries a command to copy; a present one does not
        #expect(st.items.filter { !$0.ok && ($0.part == .ffmpeg || $0.part == .python) }.allSatisfy { $0.fix?.contains("brew install") == true })
        #expect(st.items.filter(\.ok).allSatisfy { $0.fix == nil })
    }

    @Test func completeLayoutIsReadyAndAShortModelOrUnfinishedVenvIsNot() throws {
        let home = try tmp("full"); defer { try? FileManager.default.removeItem(at: home) }
        try fakeHome(home)
        let sys = home.appendingPathComponent("sys")
        try touchExec(sys.appendingPathComponent("ffmpeg")); try touchExec(sys.appendingPathComponent("python3.12"))
        let env = ["PUTARANFILE_HOME": home.path, "PUTARANFILE_FFMPEG": sys.appendingPathComponent("ffmpeg").path,
                   "PUTARANFILE_PYTHON": sys.appendingPathComponent("python3.12").path]
        #expect(Setup.status(env: env).ready)
        // a half-downloaded model must not count as installed
        let h = try FileHandle(forWritingTo: home.appendingPathComponent("smart-rembg/models/BiRefNet-general.onnx"))
        try h.truncate(atOffset: 1_000); try h.close()
        let st = Setup.status(env: env)
        #expect(!st.ok(.models) && st.ok(.engine) && st.ok(.filee) && st.canPrepare)
        // a venv whose pip install never finished is not an engine
        try FileManager.default.removeItem(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/torch"))
        #expect(!Setup.status(env: env).ok(.engine))
    }

    @Test func withoutPythonOnlyFileeCanBePrepared() throws {
        let home = try tmp("nopy"); defer { try? FileManager.default.removeItem(at: home) }
        try touchExec(home.appendingPathComponent("filee/Filee.app/Contents/MacOS/filee-cli"))  // filee there; engine and models are not
        let st = Setup.status(env: ["PUTARANFILE_HOME": home.path, "PUTARANFILE_PYTHON": "/nonexistent/python3.12"])
        // PUTARANFILE_PYTHON is only an extra candidate: a real Python 3.12 on this Mac may still be found
        if !st.ok(.python) { #expect(st.ok(.filee) && !st.canPrepare) } else { #expect(st.canPrepare) }
    }
}

@Suite struct SetupRunnerTests {
    private func tarball(_ dir: URL) throws -> (URL, String, Int64) {
        let top = dir.appendingPathComponent("src/Filee-9-osx-arm64")
        try touchExec(top.appendingPathComponent("Filee.app/Contents/MacOS/filee-cli"))
        try touchExec(top.appendingPathComponent("install.sh"))
        try touchExec(top.appendingPathComponent("uninstall.sh"))
        try "MIT".write(to: top.appendingPathComponent("LICENSE"), atomically: true, encoding: .utf8)
        let tgz = dir.appendingPathComponent("f.tar.gz")
        try sh(["tar", "-czf", tgz.path, "-C", dir.appendingPathComponent("src").path, "Filee-9-osx-arm64"])
        return (tgz, try SetupRunner.sha256(of: tgz), SetupRunner.size(of: tgz))
    }

    @Test func installsFileeOnlyAfterTheChecksumMatchesAndNeverKeepsTheSystemInstaller() async throws {
        let dir = try tmp("filee"); defer { try? FileManager.default.removeItem(at: dir) }
        let (tgz, sha, bytes) = try tarball(dir)
        let home = dir.appendingPathComponent("home")
        let env = ["PUTARANFILE_HOME": home.path]
        var src = SetupRunner.Source.standard
        src.fileeURL = tgz.absoluteString; src.fileeBytes = bytes; src.fileeSHA256 = String(repeating: "0", count: 64)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".downloads"), withIntermediateDirectories: true)

        // wrong checksum: refused, nothing installed, the download is thrown away
        await #expect(throws: SetupError.self) { try await SetupRunner(env: env, source: src).installFilee { _ in } }
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("filee").path))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".downloads/filee.tar.gz.part").path))

        src.fileeSHA256 = sha
        try await SetupRunner(env: env, source: src).installFilee { _ in }
        #expect(Sidecar.locateFilee(env: env) != nil)
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("filee/LICENSE").path))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("filee/install.sh").path))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("filee/uninstall.sh").path))
    }

    @Test func fetchesExactlyThePinnedMatAnyoneFilesAndOnlyPublishesWhenAllArrived() async throws {
        let dir = try tmp("matanyone"); defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default, remote = dir.appendingPathComponent("remote"), home = dir.appendingPathComponent("Application Support/PutaranFile")
        for f in Setup.matanyoneFiles where f != "matanyone/__init__.py" {
            try fm.createDirectory(at: remote.appendingPathComponent(f).deletingLastPathComponent(), withIntermediateDirectories: true)
            try f.write(to: remote.appendingPathComponent(f), atomically: true, encoding: .utf8)
        }
        var src = SetupRunner.Source.standard; src.matanyoneBase = "file://" + remote.path
        try fm.createDirectory(at: home.appendingPathComponent(".downloads"), withIntermediateDirectories: true)

        // one file missing on the server: nothing is published, so the engine does not look installed
        await #expect(throws: SetupError.self) { try await SetupRunner(env: ["PUTARANFILE_HOME": home.path], source: src).installMatAnyone() }
        #expect(!fm.fileExists(atPath: home.appendingPathComponent("smart-rembg/vendor").path))

        try "x".write(to: remote.appendingPathComponent("matanyone/__init__.py"), atomically: true, encoding: .utf8)
        try await SetupRunner(env: ["PUTARANFILE_HOME": home.path], source: src).installMatAnyone()
        let v = home.appendingPathComponent("smart-rembg/vendor/MatAnyone")
        #expect(Setup.matanyoneFiles.allSatisfy { fm.fileExists(atPath: v.appendingPathComponent($0).path) })
        #expect(Setup.matanyoneFiles.count == 58 && Setup.matanyoneFiles.contains("LICENSE"))
    }

    @Test func copiesTheBundledScriptsWithoutBytecodeAndNeverWritesThroughASymlink() throws {
        let dir = try tmp("scripts"); defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let src = dir.appendingPathComponent("bundle/smart-rembg")
        try touchExec(src.appendingPathComponent("smart-rembg"))
        try fm.createDirectory(at: src.appendingPathComponent("smart_rembg/__pycache__"), withIntermediateDirectories: true)
        try "x".write(to: src.appendingPathComponent("smart_rembg/cli.py"), atomically: true, encoding: .utf8)
        try "x".write(to: src.appendingPathComponent("smart_rembg/__pycache__/cli.pyc"), atomically: true, encoding: .utf8)
        for r in ["photo", "video"] { try "x==1\n".write(to: src.appendingPathComponent("requirements.\(r).lock.txt"), atomically: true, encoding: .utf8) }
        var source = SetupRunner.Source.standard; source.scripts = src

        let home = dir.appendingPathComponent("home")
        try SetupRunner(env: ["PUTARANFILE_HOME": home.path], source: source).syncScripts()
        let out = home.appendingPathComponent("smart-rembg")
        #expect(fm.isExecutableFile(atPath: out.appendingPathComponent("smart-rembg").path))
        #expect(fm.fileExists(atPath: out.appendingPathComponent("smart_rembg/cli.py").path))
        #expect(!fm.fileExists(atPath: out.appendingPathComponent("smart_rembg/__pycache__").path))
        #expect(fm.fileExists(atPath: out.appendingPathComponent("requirements.photo.lock.txt").path) && fm.fileExists(atPath: out.appendingPathComponent("requirements.video.lock.txt").path))
        #expect(Sidecar.locate(env: ["PUTARANFILE_HOME": home.path]) != nil)

        // a developer's linked checkout is left alone
        let dev = dir.appendingPathComponent("dev"); try fm.createDirectory(at: dev, withIntermediateDirectories: true)
        let home2 = dir.appendingPathComponent("home2"); try fm.createDirectory(at: home2, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home2.appendingPathComponent("smart-rembg"), withDestinationURL: dev)
        try SetupRunner(env: ["PUTARANFILE_HOME": home2.path], source: source).syncScripts()
        #expect(try fm.contentsOfDirectory(atPath: dev.path).isEmpty)
    }

    @Test func missingBundledScriptsIsAnExplainedError() {
        var source = SetupRunner.Source.standard; source.scripts = nil
        #expect(throws: SetupError.self) { try SetupRunner(env: ["PUTARANFILE_HOME": "/nonexistent/x"], source: source).syncScripts() }
    }
}
