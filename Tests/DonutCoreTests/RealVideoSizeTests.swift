import Foundation
import Testing
@testable import DonutCore

private let fm = FileManager.default
private let ffmpeg = Sidecar.locateFFmpeg()
private let ffprobe: URL? = ffmpeg.map { $0.deletingLastPathComponent().appendingPathComponent("ffprobe") }.flatMap { fm.isExecutableFile(atPath: $0.path) ? $0 : nil }
private let ready = ffmpeg != nil && ffprobe != nil

private func run(_ exe: URL, _ args: [String]) throws -> String {
    let p = Process(); p.executableURL = exe; p.arguments = args
    let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
    try p.run()
    let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    try #require(p.terminationStatus == 0, "\(exe.lastPathComponent) \(args.joined(separator: " ")) → \(String(decoding: e.suffix(400), as: UTF8.self))")
    return String(decoding: o, as: UTF8.self)
}

/// The size the file really has (ffprobe), and what its streams are.
private func probe(_ u: URL) throws -> (w: Int, h: Int, v: String, a: String?) {
    let v = try run(ffprobe!, ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height", "-of", "csv=p=0", u.path]).trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",")
    let a = try run(ffprobe!, ["-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_name", "-of", "csv=p=0", u.path]).trimmingCharacters(in: .whitespacesAndNewlines)
    // csv puts the fields in the stream's own order: codec_name,width,height
    return (Int(v[1])!, Int(v[2])!, String(v[0]), a.isEmpty ? nil : a)
}

/// Real ffmpeg on real (generated, 1 s) videos, through the same `Sidecar.runner` + `JobCenter` path as the app: the size that comes out is the size the rule says.
/// Skipped, not failed, without ffmpeg and ffprobe.
@Suite(.serialized, .enabled(if: ready)) @MainActor struct RealVideoSizeTests {
    let dir: URL
    init() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("pf-vsize-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func sample(_ name: String, _ size: String, audio: Bool = true) throws -> URL {
        let u = dir.appendingPathComponent(name)
        var a = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=\(size):rate=10:duration=1"]
        if audio { a += ["-f", "lavfi", "-i", "sine=frequency=440:duration=1"] }
        a += ["-c:v", "libx264", "-pix_fmt", size.hasSuffix("479") || size.hasPrefix("853") ? "yuv444p" : "yuv420p"] + (audio ? ["-c:a", "aac", "-shortest"] : []) + [u.path]
        _ = try run(ffmpeg!, a)
        return u
    }

    @discardableResult
    private func convert(_ src: URL, _ action: Action, _ r: VideoResolution, level: CompressLevel = .seimbang) async throws -> URL {
        let out = dir.appendingPathComponent("out-\(UUID().uuidString.prefix(6))"); try fm.createDirectory(at: out, withIntermediateDirectories: true)
        let c = JobCenter(store: RecentStore(url: nil)) { j, plan in try Sidecar.runner(for: j, plan: plan) }
        var s = AppSettings(outputFolder: out, compress: level); s.videoResolution = r
        c.submit([src], action: action, preset: .hevcAlpha, settings: s)
        let end = Date().addingTimeInterval(120)
        while (c.jobs.count > 0 || c.recent.isEmpty) && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        let item = try #require(c.recent.first, "no result")
        try #require(item.ok, "\(item.detail ?? "failed")")
        return URL(fileURLWithPath: try #require(item.outputs.first))
    }

    @Test func landscape1080To720And144() async throws {
        let src = try sample("land.mp4", "1920x1080")
        for r in [VideoResolution.p720, .p480, .p144] {
            let o = try await convert(src, .compress, r), p = try probe(o), want = r.outputSize(width: 1920, height: 1080)
            #expect((p.w, p.h) == (want.width, want.height) && p.w % 2 == 0 && p.h % 2 == 0, "\(r): \(p.w)x\(p.h)")
            #expect(o.lastPathComponent == "land_compressed_\(r.rawValue).mp4" && p.v == "h264")
        }
        let p720 = try probe(try await convert(src, .compress, .p720)), p144 = try probe(try await convert(src, .compress, .p144))
        #expect((p720.w, p720.h) == (1280, 720) && (p144.w, p144.h) == (256, 144))
    }

    @Test func portraitScalesByTheShortSide() async throws {
        let src = try sample("port.mp4", "1080x1920")
        let p720 = try probe(try await convert(src, .compress, .p720)), p144 = try probe(try await convert(src, .compress, .p144))
        #expect((p720.w, p720.h) == (720, 1280) && (p144.w, p144.h) == (144, 256))
    }

    @Test func aSmallerVideoIsNeverUpscaled() async throws {
        let src = try sample("small.mp4", "854x480")
        let p = try probe(try await convert(src, .compress, .p720))
        #expect((p.w, p.h) == (854, 480), "480p asked for 720p stays 480p")
    }

    @Test func anOddSourceStillEncodes() async throws {
        let src = try sample("odd.mkv", "853x479")  // x264 trims it to 852x478 on the way in; the point is that nothing downstream breaks
        for r in [VideoResolution.p720, .p144] {
            let p = try probe(try await convert(src, .compress, r))
            #expect(p.w % 2 == 0 && p.h % 2 == 0)
        }
    }

    @Test func theLowSizesShrinkTheAudioToo() async throws {
        let src = try sample("clip.mp4", "640x360")
        let big = try await convert(src, .compress, .asli), tiny = try await convert(src, .compress, .p144)
        let audioBig = try probe(big).a, audioTiny = try probe(tiny).a
        #expect(audioBig == "aac" && audioTiny == "aac")
        let size = { (u: URL) in (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
        #expect(size(tiny) < size(big), "144p is lighter than the original-size compress")
    }

    @Test func conversionsToEachContainerFollowTheSize() async throws {
        let src = try sample("movie.avi.mkv", "1280x720")
        for (target, codec) in [("mp4", "h264"), ("mov", "h264"), ("mkv", "h264"), ("webm", "vp9")] {
            let o = try await convert(src, .convert(target), .p360), p = try probe(o)
            #expect((p.w, p.h) == (640, 360) && p.v == codec && o.pathExtension == target && o.lastPathComponent.contains("_360p"), "\(target): \(p.w)x\(p.h) \(p.v) \(o.lastPathComponent)")
            if target == "webm" { #expect(p.a == "opus") }
        }
    }

    @Test func theFixed720pTargetIgnoresThePreference() async throws {
        let src = try sample("fixed.mp4", "1920x1080")
        let o = try await convert(src, .convert("720p"), .p144), p = try probe(o)
        #expect((p.w, p.h) == (1280, 720) && o.lastPathComponent == "fixed_720p.mp4")
    }

    @Test func nothingIsLeftBehind() async throws {
        let src = try sample("clean.mp4", "640x360")
        _ = try await convert(src, .compress, .p240)
        let left = (fm.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { $0.lastPathComponent.hasPrefix(".putaranfile-") }
        #expect(left.isEmpty, "staging folders are gone")
        try? fm.removeItem(at: dir)
    }
}
