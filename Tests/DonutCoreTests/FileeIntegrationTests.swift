import Darwin
import Foundation
import Testing
@testable import DonutCore

private func pgrep(_ pattern: String) -> [String] {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-fl", pattern]
    let out = Pipe(); p.standardOutput = out; try? p.run(); p.waitUntilExit()
    return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
}

private let filee = Sidecar.locateFilee()
private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
/// The sample images live in `gambar/`, which is git-ignored: a fresh checkout does not have them. Tests that need them are skipped, not failed.
private let haveSamples = FileManager.default.fileExists(atPath: root.appendingPathComponent("gambar/gambar1.png").path)

/// Real `filee` CLI (tools/filee, installed in M3). Skipped, not failed, on a machine that does not have it.
@Suite(.serialized, .enabled(if: filee != nil)) struct FileeIntegrationTests {
    private func temp(_ name: String) throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("pf-filee-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func everyCatalogTargetIsAReallyBuiltInTarget() async throws {
        let samples: [FileClass: String] = [.photo: "png", .video: "mov", .audio: "wav", .pdf: "pdf", .document: "docx",
                                            .text: "md", .spreadsheet: "xlsx", .presentation: "pptx", .archive: "zip"]
        for (cls, ext) in samples {
            let out = try await ProcessRunner(executable: filee!.path, arguments: ["formats", ext, "--json"], captureStdout: true).run { _ in }
            let doc = try #require(try JSONSerialization.jsonObject(with: Data(out.stdout.utf8)) as? [String: Any], "formats \(ext): \(out.stderrTail)")
            let targets = Set(doc["targets"] as? [String] ?? [])
            let t = FormatCatalog.targets(for: cls, ext: ext)
            let missing = (t.a + t.b).filter { !targets.contains($0) && !FormatCatalog.ffmpegOnly.contains($0) }
            #expect(missing.isEmpty, "\(cls) (.\(ext)): not built-in in filee: \(missing)")
            #expect(Set(FormatCatalog.all.filter { $0.0 == cls }.map(\.1)).subtracting(FormatCatalog.ffmpegOnly).isSubset(of: targets.union([ext])))
        }
    }

    @Test(.enabled(if: haveSamples, "gambar/gambar1.png tidak ada (folder gambar/ ada di .gitignore)")) @MainActor func convertsARealFileThroughJobCenterAndNeverOverwrites() async throws {
        let dir = try temp("convert"); defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("gambar1.png")
        try FileManager.default.copyItem(at: root.appendingPathComponent("gambar/gambar1.png"), to: src)
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in
            try Sidecar.runner(for: j, plan: plan)
        }
        for round in 1...2 {  // the second run must add a number, not replace the first result
            c.submit([src], action: .convert("webp"), preset: .hevcAlpha)
            let end = Date().addingTimeInterval(60)
            while c.recent.count < round && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        }
        #expect(c.recent.count == 2 && c.recent.allSatisfy(\.ok), "\(c.recent.map { $0.detail ?? "ok" })")
        let outs = Set(c.recent.flatMap(\.outputs).map { URL(fileURLWithPath: $0).lastPathComponent })
        #expect(outs == ["gambar1.webp", "gambar1 (2).webp"], "\(outs)")
        for o in c.recent.flatMap(\.outputs) {
            let head = try Data(contentsOf: URL(fileURLWithPath: o)).prefix(12)
            #expect(head.prefix(4) == Data("RIFF".utf8) && head.suffix(4) == Data("WEBP".utf8), "\(o) is not a WebP file")
        }
        #expect(pgrep("[f]ilee-cli.*pf-filee-").isEmpty)
    }

    @Test(.enabled(if: haveSamples, "gambar/gambar1.png tidak ada (folder gambar/ ada di .gitignore)")) @MainActor func convertsIntoTheChosenFolderAndLeavesTheSourceFolderUntouched() async throws {
        let src = try temp("src"), out = try temp("out")
        defer { try? FileManager.default.removeItem(at: src); try? FileManager.default.removeItem(at: out) }
        let png = src.appendingPathComponent("gambar1.png")
        try FileManager.default.copyItem(at: root.appendingPathComponent("gambar/gambar1.png"), to: png)
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in
            try Sidecar.runner(for: j, plan: plan)
        }
        c.submit([png], action: .convert("webp"), preset: .hevcAlpha, settings: AppSettings(outputFolder: out))
        let end = Date().addingTimeInterval(60)
        while c.recent.isEmpty && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(c.recent.first?.ok == true, "\(c.recent.first?.detail ?? "")")
        #expect((try FileManager.default.contentsOfDirectory(atPath: out.path)).sorted() == ["gambar1.webp"])
        #expect((try FileManager.default.contentsOfDirectory(atPath: src.path)).sorted() == ["gambar1.png"], "nothing (not even staging) next to the source")
    }

    @Test @MainActor func unsupportedConversionFailsWithFileesOwnMessage() async throws {
        let dir = try temp("bad"); defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("not-a-picture.png")
        try Data("this is text, not a png".utf8).write(to: src)
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in
            try Sidecar.runner(for: j, plan: plan)
        }
        c.submit([src], action: .convert("webp"), preset: .hevcAlpha)
        let end = Date().addingTimeInterval(60)
        while c.recent.isEmpty && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        let r = try #require(c.recent.first)
        #expect(!r.ok && !(r.detail ?? "").isEmpty, "\(r)")
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("not-a-picture.webp").path))
    }

    /// Raw filee (no staging) leaves `<name>.webm` half-written when killed: that is why JobCenter stages. This is the product path.
    @Test @MainActor func cancellingAConversionLeavesNoProcessAndNoPartialFileBehind() async throws {
        let dir = try temp("cancel"); defer { try? FileManager.default.removeItem(at: dir) }
        let clip = dir.appendingPathComponent("cancel-me-\(UUID().uuidString.prefix(6)).mp4")
        let ff = Process(); ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=30:duration=120", "-c:v", "libx264", "-preset", "ultrafast", clip.path]
        try ff.run(); ff.waitUntilExit()
        try #require(ff.terminationStatus == 0)
        let mine = "[f]fmpeg.*" + clip.lastPathComponent.replacingOccurrences(of: ".", with: "[.]")
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in
            try Sidecar.runner(for: j, plan: plan)
        }
        c.submit([clip], action: .convert("webm"), preset: .hevcAlpha)
        let end = Date().addingTimeInterval(30)
        while pgrep(mine).isEmpty && Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        #expect(!pgrep("[f]ilee-cli.*pf-filee-").isEmpty && !pgrep(mine).isEmpty, "filee and its ffmpeg should be running")
        try await Task.sleep(nanoseconds: 800_000_000)  // let it write something to the staging folder first
        let staging = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.filter { $0.hasPrefix(Filee.stagingPrefix) } ?? []
        #expect(staging.count == 1, "work happens in a hidden staging folder: \(staging)")
        let t0 = Date()
        c.cancel(c.jobs[0].id)
        let gone = Date().addingTimeInterval(5)
        while !c.jobs.isEmpty && Date() < gone { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(c.jobs.isEmpty && c.recent.isEmpty, "a cancelled job is not recorded as a result")
        #expect(Date().timeIntervalSince(t0) < 5, "cancel took \(Date().timeIntervalSince(t0)) s")
        let alive = pgrep("[f]ilee-cli.*pf-filee-") + pgrep(mine)
        #expect(alive.isEmpty, "still alive after cancel: \(alive)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.filter { $0 != clip.lastPathComponent } ?? []
        #expect(left.isEmpty, "left behind next to the source: \(left)")
    }
}
