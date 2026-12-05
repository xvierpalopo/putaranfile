import Foundation
import Testing
@testable import DonutCore

private func url(_ s: String) -> URL { URL(fileURLWithPath: s) }
private func plan(_ j: Job) -> OutputPlan { OutputNaming.plan(for: j) }
private func args(_ j: Job) -> [String] { Sidecar.arguments(for: j, plan: plan(j)) }
private func kompres(_ path: String, _ l: CompressLevel) -> Job { Job(input: url(path), action: .compress, level: l, outputDir: url("/out")) }

/// Kompres, Merge, ZIP, Extract and 720p: which engine, which arguments, which output name. No tool is started here.
@Suite struct CompressTests {
    @Test func levelsMapToStrictlySmallerSettings() {
        let l = CompressLevel.allCases
        #expect(l == [.ringan, .seimbang, .kuat] && CompressLevel.seimbang.title == "Seimbang")
        #expect(l.map(\.quality) == [85, 70, 50] && l.map(\.audioBitrate) == ["256k", "160k", "96k"])
        #expect(l.map(\.videoCRF) == [20, 26, 32] && l.map(\.pngColors) == [nil, 256, 64])
        #expect(l.allSatisfy { !$0.hint.isEmpty })
    }

    @Test func enginesAreChosenByWhatEachOneCanActuallyTune() {
        func engine(_ path: String, _ a: Action = .compress) -> Engine { Job(input: url(path), action: a).engine }
        // filee: its --quality works for these, and its PDF preset is the only PDF compressor there is
        #expect(["/x/a.jpg", "/x/a.JPEG", "/x/a.webp", "/x/a.heic", "/x/a.pdf"].allSatisfy { engine($0) == .filee })
        // ffmpeg: filee has one fixed mode for video and audio, and PNG is lossless only
        #expect(["/x/a.png", "/x/a.mp4", "/x/a.mkv", "/x/a.mp3", "/x/a.wav"].allSatisfy { engine($0) == .ffmpeg })
        #expect(engine("/x/a.mp4", .convert("720p")) == .ffmpeg && engine("/x/a.mp4", .convert("gif")) == .filee && engine("/x/a.zip", .convert("folder")) == .filee)
        #expect(engine("/x/a.pdf", .merge) == .filee && engine("/x/a", .zip) == .zip && engine("/x/a.jpg", .removeBG(.photo)) == .rembg)
        #expect(["/x/a.png", "/x/a.mov", "/x/a.mp3", "/x/a.pdf", "/x/a.jpeg", "/x/a.heic"].allSatisfy { Compress.supports(url($0)) })
        #expect(["/x/a.gif", "/x/a.tiff", "/x/a.docx", "/x/a.zip", "/x/a.avif"].allSatisfy { !Compress.supports(url($0)) })
    }

    @Test func fileeGetsTheQualityOfTheLevelForPhotosAndNoneForPdf() {
        let j = kompres("/x/a.jpg", .kuat)
        #expect(args(j) == ["convert", "/x/a.jpg", "--preset", "compress-image", "--quality", "50", "-o", plan(j).argument.path, "--json"])
        #expect(args(kompres("/x/a.webp", .ringan)).contains("85") && args(kompres("/x/a.heic", .seimbang)).contains("70"))
        let pdf = args(kompres("/x/a.pdf", .kuat))
        #expect(pdf.starts(with: ["convert", "/x/a.pdf", "--preset", "compress-pdf"]) && !pdf.contains("--quality"), "one mode: the level is not pretended")
    }

    @Test func ffmpegGetsTheLevelOfPngVideoAndAudio() throws {
        func ff(_ p: String, _ l: CompressLevel) -> [String] { args(kompres(p, l)) }
        let png = ff("/x/a.png", .seimbang).joined(separator: " ")
        #expect(png.contains("palettegen=max_colors=256") && ff("/x/a.png", .kuat).joined(separator: " ").contains("max_colors=64"))
        let lossless = ff("/x/a.png", .ringan)
        #expect(lossless.contains("-compression_level") && !lossless.joined().contains("palettegen"), "Ringan never touches a pixel")
        for (l, crf) in [(CompressLevel.ringan, "20"), (.seimbang, "26"), (.kuat, "32")] {
            let v = ff("/x/a.mov", l)
            #expect(v.contains("libx264") && v.contains(crf) && v.contains("-c:a") && v[v.firstIndex(of: "-c:a")! + 1] == "copy", "audio is copied, not re-encoded")
        }
        let jm = kompres("/x/a.mp3", .kuat), mp3 = args(jm), wav = ff("/x/a.wav", .ringan)
        #expect(mp3.contains("libmp3lame") && mp3.contains("96k") && mp3.last == plan(jm).files[0].path)
        #expect(wav.contains("aac") && wav.contains("256k") && wav.last?.hasSuffix("_compressed.m4a") == true)
        let p720 = args(Job(input: url("/x/a.mp4"), action: .convert("720p"), level: .seimbang, outputDir: url("/out")))
        #expect(p720.contains(VideoResolution.p720.scaleFilter!) && p720.last?.hasSuffix("a_720p.mp4") == true, "never upscales; short side, so a vertical video is not squeezed")
        #expect(ff("/x/a.mp4", .seimbang).contains("-progress") && ff("/x/a.mp4", .seimbang).contains("pipe:2"))
    }

    @Test func outputIsAlwaysANewNameInStagingNeverTheOriginal() {
        for (src, name) in [("/x/foto.png", "foto_compressed.png"), ("/x/foto.jpg", "foto_compressed.jpg"), ("/x/v.mkv", "v_compressed.mp4"),
                            ("/x/lagu.mp3", "lagu_compressed.mp3"), ("/x/lagu.flac", "lagu_compressed.m4a")] {
            let j = kompres(src, .seimbang), p = plan(j)
            #expect(p.files[0].lastPathComponent == name && p.files[0].path != src)
            #expect(p.argument.lastPathComponent.hasPrefix(".putaranfile-") && p.argument.deletingLastPathComponent().path == "/out")
            if j.engine == .ffmpeg { #expect(p.files[0].deletingLastPathComponent().path == p.argument.path, "ffmpeg writes inside staging only") }
        }
    }

    @Test func zipTakesRelativeNamesFromTheirSharedFolder() {
        let j = Job(inputs: [url("/x/Foto -1"), url("/x/-odd.pdf")], action: .zip, outputDir: url("/out"))
        let p = plan(j)
        #expect(p.files[0].lastPathComponent == "Arsip.zip" && j.engine == .zip)
        #expect(args(j) == ["-r", "-y", "-q", p.files[0].path, "./Foto -1", "./-odd.pdf", "-x", "*.DS_Store", "*.putaranfile-*"])
        #expect(plan(Job(input: url("/x/v1.2"), action: .zip, outputDir: url("/out"))).files[0].lastPathComponent == "v1.zip",
                "a plain file loses its extension; a real folder keeps its whole name (below)")
    }

    @Test func zipOfAFolderKeepsTheWholeFolderName() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pf-zip-\(UUID().uuidString)/proyek v1.2")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        #expect(plan(Job(input: dir, action: .zip)).files[0].lastPathComponent == "proyek v1.2.zip")
    }

    @Test func mergeAndExtractArguments() {
        let m = Job(inputs: [url("/x/a.pdf"), url("/x/b.pdf")], action: .merge)
        #expect(args(m) == ["convert", "/x/a.pdf", "/x/b.pdf", "--preset", "merge-pdf", "-o", plan(m).argument.path, "--json"])
        let e = Job(input: url("/x/a.zip"), action: .convert("folder"))
        #expect(args(e) == ["convert", "/x/a.zip", "--to", "folder", "-o", plan(e).argument.path, "--json"])
        #expect([m.title, e.title, Job(input: url("/x/a.png"), action: .convert("tgz")).title] == ["Merge PDF", "Extract", "Ke TAR.GZ"])
        #expect(kompres("/x/a.jpg", .kuat).title == "Kompres · Kuat")
    }

    @Test func ffmpegProgressReadsDurationThenPositionAndNeverReaches100() {
        let p = FFmpegProgress()
        #expect(p.event("out_time_us=1000000") == nil, "no duration yet")
        #expect(p.event("  Duration: 00:01:40.50, start: 0.000000, bitrate: 529 kb/s") == nil)
        #expect(p.event("out_time_us=N/A") == nil && p.event("frame=12") == nil)
        #expect(p.event("out_time_us=25125000") == .progress(stage: "compress", pct: 25))
        #expect(p.event("out_time_us=999000000") == .progress(stage: "compress", pct: 99))
        let image = FFmpegProgress()
        _ = image.event("  Duration: N/A, bitrate: N/A")
        #expect(image.event("out_time_us=1000") == nil, "an image has no duration: the Job stays indeterminate")
    }

    @Test func compressNeverReturnsSomethingBigger() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pf-gain-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("a.pdf"), small = dir.appendingPathComponent("small.pdf"), big = dir.appendingPathComponent("big.pdf")
        try Data(count: 1000).write(to: src); try Data(count: 400).write(to: small); try Data(count: 1000).write(to: big)
        let j = Job(input: src, action: .compress, level: .kuat)
        #expect(Compress.noGain(j, outputs: [small.path]) == nil)
        #expect(Compress.noGain(j, outputs: [big.path])?.contains("tidak lebih kecil") == true)
        #expect(Compress.noGain(Job(input: src, action: .convert("txt")), outputs: [big.path]) == nil, "only Kompres makes the promise")
    }

    @MainActor @Test func submitRoutesMergeZipAndKompresAsOneOrManyJobs() {
        func center() -> JobCenter { JobCenter(store: RecentStore(url: nil), maxActive: 0) { _, _ in ProcessRunner(executable: "/usr/bin/true") } }
        let s = AppSettings(outputFolder: url("/out"), compress: .kuat)
        let a = center()
        let skipped = a.submit([url("/x/1.pdf"), url("/x/2.pdf"), url("/x/n.txt")], action: .merge, preset: .hevcAlpha, settings: s)
        #expect(a.jobs.count == 1 && a.jobs[0].inputs.map { $0.lastPathComponent } == ["1.pdf", "2.pdf"] && skipped.map { $0.lastPathComponent } == ["n.txt"])
        #expect(center().submit([url("/x/1.pdf")], action: .merge, preset: .hevcAlpha).count == 1, "one PDF is nothing to merge")

        let z = center()
        #expect(z.submit([url("/x/a"), url("/x/b.png")], action: .zip, preset: .hevcAlpha).isEmpty && z.jobs.count == 1 && z.jobs[0].inputs.count == 2)
        let apart = center()
        #expect(apart.submit([url("/x/a"), url("/y/b.png")], action: .zip, preset: .hevcAlpha).count == 2 && apart.jobs.isEmpty, "different folders: no ./name can name both")

        let k = center()
        let no = k.submit([url("/x/a.png"), url("/x/b.gif"), url("/x/c.mp3"), url("/x/d.docx")], action: .compress, preset: .hevcAlpha, settings: s)
        #expect(k.jobs.map { $0.input.lastPathComponent } == ["a.png", "c.mp3"] && no.map { $0.lastPathComponent } == ["b.gif", "d.docx"])
        #expect(k.jobs.allSatisfy { $0.level == .kuat && $0.outputDir?.path == "/out" }, "the default level from Pengaturan reaches every Job")
    }
}
