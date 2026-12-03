import Darwin
import Foundation
import Testing
@testable import DonutCore

/// Real `smart-rembg` + real models (~1 GB RAM, ~1 min). Off by default: `PUTARANFILE_E2E=1 swift test --filter E2E`.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PUTARANFILE_E2E"] != nil)) struct E2ETests {
    private let tools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tools/smart-rembg")

    /// Matching processes, with their command lines (so a failure says what is still alive).
    private func pgrep(_ pattern: String) -> [String] {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-fl", pattern]
        let out = Pipe(); p.standardOutput = out; try? p.run(); p.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
    }

    @Test func doctorSpeaksTheContract() async throws {
        let tool = try #require(Sidecar.locate())
        var seen: [JobEvent] = []
        let box = NSLock()
        // the profile this machine really has: full in a developer checkout, photo for a Standard package; run with the interpreter the app would pick
        let profile: StorageProfile = Runtime.engine(markers: Setup.engineMarkers(.full)) != nil ? .full : .photo
        let engine = Runtime.engine(markers: Setup.engineMarkers(profile))
        let out = try await ProcessRunner(executable: tool.path, arguments: ["doctor", "--profile", profile.rawValue], environment: Runtime.environment(engine: engine))
            .run { e in box.lock(); seen.append(e); box.unlock() }
        #expect(out.exitCode == 0 && out.malformedLines == 0)
        #expect(seen.contains(.doctor(ok: true, missing: [])))
    }

    @Test @MainActor func photoJobThroughJobCenterWritesRGBAPng() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pf-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("headphones.jpg")
        try FileManager.default.copyItem(at: tools.appendingPathComponent("tests/fixtures/headphones_src.jpg"), to: src)
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in try Sidecar.runner(for: j, plan: plan) }  // the very factory the app uses
        c.submitRemoveBG([src], settings: AppSettings())
        let end = Date().addingTimeInterval(180)
        while !c.jobs.isEmpty && Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        let r = try #require(c.recent.first)
        #expect(r.ok, "\(r.detail ?? "")")
        let png = try Data(contentsOf: URL(fileURLWithPath: try #require(r.outputs.first)))
        #expect(png.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) && png[25] == 6)  // IHDR colour type 6 = RGBA
        #expect(pgrep("[s]mart_rembg").isEmpty, "\(pgrep("[s]mart_rembg"))")
    }

    @Test(.enabled(if: Runtime.engine(markers: Setup.engineMarkers(.full)) != nil)) func cancellingARealVideoJobLeavesNoProcessBehind() async throws {
        let tool = try #require(Sidecar.locate())
        let clip = tools.appendingPathComponent("out/test_clip.mp4").path
        try #require(FileManager.default.fileExists(atPath: clip), "run the M1 pytest once to create out/test_clip.mp4")
        let stem = FileManager.default.temporaryDirectory.appendingPathComponent("pf-cancel-\(UUID().uuidString)").path
        let runner = ProcessRunner(executable: tool.path, arguments: ["video", clip, "-o", stem, "--format", "both"], environment: Runtime.environment(engine: Runtime.engine(markers: Setup.engineMarkers(.full))))
        let box = Box()
        let task = Task { try await runner.run { e in
            if case .progress(let stage, let pct) = e, stage == "matting", pct >= 15 { box.reached.signal() }
            if e == .cancelled { box.sawCancelled = true }
        } }
        #expect(box.reached.wait(timeout: .now() + 150) == .success, "never reached the matting stage")
        #expect(!pgrep("[s]mart_rembg").isEmpty && !pgrep("[t]est_clip[.]mp4").isEmpty)  // python + ffmpeg really are running
        let t0 = Date()
        runner.cancel()
        let out = try await task.value
        #expect(out.cancelled && out.exitCode == 130 && box.sawCancelled)  // the sidecar handled SIGTERM itself
        #expect(Date().timeIntervalSince(t0) < 3)
        let alive = pgrep("[s]mart_rembg") + pgrep("[t]est_clip[.]mp4")
        #expect(alive.isEmpty, "still alive: \(alive)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path))?.filter { $0.hasPrefix("pf-cancel-") } ?? []
        #expect(left.isEmpty, "partial output left behind: \(left)")
    }

    final class Box: @unchecked Sendable { let reached = DispatchSemaphore(value: 0); var sawCancelled = false }
}
