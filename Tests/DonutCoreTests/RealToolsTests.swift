import Darwin
import Foundation
import PDFKit
import Testing
@testable import DonutCore

private func pgrep(_ pattern: String) -> [String] {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-fl", pattern]
    let out = Pipe(); p.standardOutput = out; try? p.run(); p.waitUntilExit()
    return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
}

/// Tools still working on this suite's files (every path in their arguments contains "pf-real-"); a pattern on the tool's name
/// alone would also match any shell that merely mentions it.
private func busy() -> [String] { pgrep("[p]f-real-") }

private let ready = Sidecar.locateFilee() != nil && Sidecar.locateFFmpeg() != nil
private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
private let fm = FileManager.default
/// The sample images live in `gambar/`, which is git-ignored: a fresh checkout does not have them. Tests that need them are skipped, not failed.
private let haveSamples = FileManager.default.fileExists(atPath: root.appendingPathComponent("gambar/gambar1.png").path)

private func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? -1 }
private func head(_ p: String, _ n: Int = 8) -> Data { (try? Data(contentsOf: URL(fileURLWithPath: p)))?.prefix(n) ?? Data() }

private func ffmpeg(_ args: [String]) throws {
    let p = Process(); p.executableURL = Sidecar.locateFFmpeg(); p.arguments = ["-v", "error", "-y"] + args
    try p.run(); p.waitUntilExit(); try #require(p.terminationStatus == 0, "ffmpeg \(args)")
}

private func probe(_ u: URL, _ entries: String) -> [String] {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffprobe")
    p.arguments = ["-v", "error", "-show_entries", entries, "-of", "csv=p=0", u.path]
    let out = Pipe(); p.standardOutput = out; try? p.run(); p.waitUntilExit()
    return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
}

/// Real `filee` + real ffmpeg + real zip, through the same JobCenter the app uses. Skipped, not failed, without the tools.
@Suite(.serialized, .enabled(if: ready)) @MainActor struct RealToolsTests {
    let dir: URL
    init() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("pf-real-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func center() -> JobCenter { JobCenter(store: RecentStore(url: nil)) { j, plan in try Sidecar.runner(for: j, plan: plan) } }

    /// Runs one action to the end and returns what the Recent list says. `out`: a folder of its own so levels do not collide.
    @discardableResult
    private func run(_ files: [URL], _ action: Action, level: CompressLevel = .seimbang, out: String? = nil, timeout: TimeInterval = 120,
                     on c: JobCenter? = nil) async throws -> RecentItem {
        let c = c ?? center()
        let dest = out.map { dir.appendingPathComponent($0) }
        if let dest { try fm.createDirectory(at: dest, withIntermediateDirectories: true) }
        let before = c.recent.count
        c.submit(files, action: action, preset: .hevcAlpha, settings: AppSettings(outputFolder: dest, compress: level))
        let end = Date().addingTimeInterval(timeout)
        while (c.jobs.count > 0 || c.recent.count == before) && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        return try #require(c.recent.first, "no result for \(action)")
    }

    private func copy(_ name: String, from: URL) throws -> URL {
        let u = dir.appendingPathComponent(name); try fm.copyItem(at: from, to: u); return u
    }

    private func clip(seconds: Int = 4) throws -> URL {
        let real = root.appendingPathComponent("tools/smart-rembg/out/test_clip.mp4")
        if fm.fileExists(atPath: real.path), seconds == 4 { return try copy("test_clip.mp4", from: real) }
        let u = dir.appendingPathComponent("gen-\(seconds)s.mp4")
        try ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=\(seconds)", "-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)",
                    "-c:v", "libx264", "-preset", "ultrafast", "-b:v", "6M", "-c:a", "aac", "-b:a", "128k", u.path])
        return u
    }

    private func sizes(_ r: [RecentItem]) -> [Int] { r.map { size(URL(fileURLWithPath: $0.outputs[0])) } }

    // MARK: Kompres

    @Test(.enabled(if: haveSamples, "gambar/gambar1.png tidak ada (folder gambar/ ada di .gitignore)")) func photoLevelsOrderRingan_Seimbang_Kuat_AndTheOriginalIsUntouched() async throws {
        defer { try? fm.removeItem(at: dir) }
        for ext in ["png", "jpg"] {  // PNG: ffmpeg (palette). JPG: filee --quality
            let src = try copy("gambar1." + ext, from: root.appendingPathComponent("gambar/gambar1.\(ext)"))
            let sha = try Data(contentsOf: src), before = size(src)
            var r: [RecentItem] = []
            for l in CompressLevel.allCases { r.append(try await run([src], .compress, level: l, out: "\(ext)-\(l.rawValue)")) }
            let why = r.map { $0.detail ?? "ok" }
            #expect(r.allSatisfy { $0.ok }, "\(ext): \(why)")
            let s = sizes(r)
            print("RESULT kompres \(ext): asli \(before) B | Ringan \(s[0]) | Seimbang \(s[1]) | Kuat \(s[2])  (Kuat = \(100 * s[2] / before)% dari asli)")
            #expect(s[2] < s[1] && s[1] < s[0] && s[0] < before, "\(ext): \(s) vs \(before)")
            #expect(r.allSatisfy { URL(fileURLWithPath: $0.outputs[0]).lastPathComponent == "gambar1_compressed.\(ext)" })
            #expect(try Data(contentsOf: src) == sha, "the original is never touched")
            #expect(head(r[0].outputs[0], 4) == Data([0x89, 0x50, 0x4E, 0x47]) || ext == "jpg")
            #expect(head(r[2].outputs[0], 3) == Data([0xFF, 0xD8, 0xFF]) || ext == "png")
        }
        #expect(busy().isEmpty, "\(busy())")
    }

    @Test func compressedPngKeepsItsTransparency() async throws {
        defer { try? fm.removeItem(at: dir) }
        let src = try copy("cutout.png", from: root.appendingPathComponent("gambar/gambar1_removebg.png"))
        for l in [CompressLevel.ringan, .kuat] {
            let r = try await run([src], .compress, level: l, out: l.rawValue)
            #expect(r.ok, "\(r.detail ?? "")")
            let fmt = probe(URL(fileURLWithPath: r.outputs[0]), "stream=pix_fmt").first ?? ""
            #expect(fmt.contains("a") || fmt == "pal8", "\(l): \(fmt)")  // rgba / pal8 (palette with a transparent entry)
        }
    }

    @Test func videoLevelsOrderKeepAudioAndLeaveNoProcess() async throws {
        defer { try? fm.removeItem(at: dir) }
        let src = try clip()
        let before = size(src), audio = probe(src, "stream=codec_name,channels,sample_rate").filter { !$0.contains("h264") }
        let ringan = try await run([src], .compress, level: .ringan, out: "r"), kuat = try await run([src], .compress, level: .kuat, out: "k")
        #expect(ringan.ok && kuat.ok, "\(ringan.detail ?? "") \(kuat.detail ?? "")")
        let (a, b) = (size(URL(fileURLWithPath: ringan.outputs[0])), size(URL(fileURLWithPath: kuat.outputs[0])))
        print("RESULT kompres video: asli \(before) B | Ringan \(a) | Kuat \(b)")
        #expect(b < a && a < before, "\(b) < \(a) < \(before)")
        for r in [ringan, kuat] {
            let u = URL(fileURLWithPath: r.outputs[0])
            #expect(u.lastPathComponent == "test_clip_compressed.mp4" || u.lastPathComponent == "gen-4s_compressed.mp4")
            #expect(probe(u, "stream=codec_name").contains("h264"))
            #expect(probe(u, "stream=codec_name,channels,sample_rate").filter { !$0.contains("h264") } == audio, "audio is intact: same codec, channels, rate")
            let d = (probe(u, "format=duration").first.flatMap(Double.init) ?? 0), d0 = (probe(src, "format=duration").first.flatMap(Double.init) ?? 1)
            #expect(abs(d - d0) < 0.3, "same length: \(d) vs \(d0)")
        }
        #expect(busy().isEmpty, "\(busy())")
    }

    @Test func cancellingAVideoCompressLeavesNoProcessAndNoFile() async throws {
        defer { try? fm.removeItem(at: dir) }
        let src = try clip(seconds: 90)
        let c = center(), seen = Progress()
        c.submit([src], action: .compress, preset: .hevcAlpha, settings: AppSettings(compress: .ringan))
        let end = Date().addingTimeInterval(30)
        while busy().isEmpty && Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        #expect(!busy().isEmpty, "ffmpeg should be running")
        // real-time progress: it moves above 0 while ffmpeg is still working
        while (c.jobs.first?.pct ?? 0) < 1 && Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        seen.pct = c.jobs.first?.pct ?? 0
        let t0 = Date()
        c.cancel(c.jobs[0].id)
        while !c.jobs.isEmpty && Date().timeIntervalSince(t0) < 8 { try await Task.sleep(nanoseconds: 20_000_000) }
        print("RESULT cancel video: progres terbaca \(String(format: "%.1f", seen.pct))% sebelum cancel; selesai dibatalkan dalam \(String(format: "%.2f", Date().timeIntervalSince(t0))) dtk")
        #expect(seen.pct > 0, "progress is read in real time")
        #expect(c.jobs.isEmpty && c.recent.isEmpty, "a cancelled job is not a result")
        #expect(Date().timeIntervalSince(t0) < 5)
        #expect(busy().isEmpty, "alive: \(busy())")
        let left = (try? fm.contentsOfDirectory(atPath: dir.path))?.filter { $0 != src.lastPathComponent } ?? []
        #expect(left.isEmpty, "left behind: \(left)")
    }
    private final class Progress { var pct = 0.0 }

    @Test func audioLevelsOrderAndKeepTheLength() async throws {
        defer { try? fm.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("tone.wav")
        try ffmpeg(["-f", "lavfi", "-i", "sine=frequency=440:duration=6", "-ac", "2", wav.path])
        let mp3 = dir.appendingPathComponent("tone.mp3")
        try ffmpeg(["-i", wav.path, "-b:a", "320k", mp3.path])
        for src in [wav, mp3] {
            var r: [RecentItem] = []
            for l in CompressLevel.allCases { r.append(try await run([src], .compress, level: l, out: "\(src.pathExtension)-\(l.rawValue)")) }
            let why = r.map { $0.detail ?? "ok" }
            #expect(r.allSatisfy { $0.ok }, "\(why)")
            let s = sizes(r)
            print("RESULT kompres audio \(src.pathExtension): asli \(size(src)) B | Ringan \(s[0]) | Seimbang \(s[1]) | Kuat \(s[2])")
            #expect(s[2] < s[1] && s[1] < s[0], "\(s)")
            #expect(r.allSatisfy { abs((probe(URL(fileURLWithPath: $0.outputs[0]), "format=duration").first.flatMap(Double.init) ?? 0) - 6) < 0.3 })
        }
    }

    @Test(.enabled(if: haveSamples, "gambar/gambar1.png tidak ada (folder gambar/ ada di .gitignore)")) func pdfCompressGivesAValidSmallerPdfAndTheOriginalSurvives() async throws {
        defer { try? fm.removeItem(at: dir) }
        let png = try copy("gambar1.png", from: root.appendingPathComponent("gambar/gambar1.png"))
        let pdf = (try await run([png], .convert("pdf"), out: "mk")).outputs[0]
        let src = try copy("scan.pdf", from: URL(fileURLWithPath: pdf)), before = size(src), sha = try Data(contentsOf: src)
        let r = try await run([src], .compress, out: "c")
        #expect(r.ok, "\(r.detail ?? "")")
        let out = URL(fileURLWithPath: r.outputs[0])
        print("RESULT kompres pdf: asli \(before) B | hasil \(size(out)) B (\(100 * size(out) / before)%)")
        #expect(out.lastPathComponent == "scan_compressed.pdf" && size(out) < before)
        let doc = try #require(PDFDocument(url: out), "the result must open as a PDF")
        #expect(doc.pageCount == 1 && head(out.path, 5) == Data("%PDF-".utf8))
        #expect(try Data(contentsOf: src) == sha)
        // a PDF that is already small: honest message, no bigger file
        let tiny = (try await run([try copy("t.md", from: try { let u = dir.appendingPathComponent("seed.md"); try "# Judul\n\nIsi.\n".write(to: u, atomically: true, encoding: .utf8); return u }())], .convert("pdf"), out: "tiny")).outputs[0]
        let t = try await run([URL(fileURLWithPath: tiny)], .compress, out: "tiny2")
        print("RESULT kompres pdf kecil: ok=\(t.ok) \(t.detail ?? "")")
        #expect(t.ok || (t.detail ?? "").contains("tidak lebih kecil"), "\(t.detail ?? "")")
    }

    @Test func otherPhotoFormatsAndABrokenFileFailWithAMessageAndLeaveNothing() async throws {
        defer { try? fm.removeItem(at: dir) }
        let jpg = try copy("foto.jpg", from: root.appendingPathComponent("gambar/gambar1.jpg"))
        let webp = URL(fileURLWithPath: try await run([jpg], .convert("webp"), out: "w").outputs[0])
        let heic = URL(fileURLWithPath: try await run([jpg], .convert("heic"), out: "h").outputs[0])
        let jpeg = try copy("foto.JPEG", from: jpg)
        for f in [webp, heic, jpeg] {
            let r = try await run([f], .compress, level: .kuat, out: "k-" + f.pathExtension.lowercased())
            #expect(r.ok && size(URL(fileURLWithPath: r.outputs[0])) < size(f), "\(f.lastPathComponent): \(r.detail ?? "") \(r.outputs)")
            #expect(URL(fileURLWithPath: r.outputs[0]).lastPathComponent.hasPrefix("foto_compressed."))
        }
        // not a video at all: ffmpeg's own words, no result, no staging folder left
        let bad = dir.appendingPathComponent("rusak.mp4"); try Data("bukan video".utf8).write(to: bad)
        let r = try await run([bad], .compress, out: "bad")
        print("RESULT file rusak: ok=\(r.ok) \(r.detail ?? "")")
        #expect(!r.ok && !(r.detail ?? "").isEmpty && !(r.detail ?? "").contains("out_time"), "\(r.detail ?? "")")
        let left = (try? fm.contentsOfDirectory(atPath: dir.appendingPathComponent("bad").path)) ?? []
        #expect(left.isEmpty, "left behind: \(left)")
    }

    // MARK: ZIP, Extract, Merge, 720p

    @Test func zipExtractRoundTripAndMerge() async throws {
        defer { try? fm.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("proyek v1.2"), sub = folder.appendingPathComponent("isi")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        try "halo".write(to: sub.appendingPathComponent("a b.txt"), atomically: true, encoding: .utf8)
        try "ds".write(to: folder.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
        let loose = dir.appendingPathComponent("lepas.txt"); try "x".write(to: loose, atomically: true, encoding: .utf8)
        let z = try await run([folder, loose], .zip)
        #expect(z.ok && URL(fileURLWithPath: z.outputs[0]).lastPathComponent == "Arsip.zip", "\(z.detail ?? "")")
        let listing = Process(); listing.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); listing.arguments = ["-Z1", z.outputs[0]]
        let pipe = Pipe(); listing.standardOutput = pipe; try listing.run(); listing.waitUntilExit()
        let names = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(Set(names) == ["proyek v1.2/", "proyek v1.2/isi/", "proyek v1.2/isi/a b.txt", "lepas.txt"], "\(names)")
        let one = try await run([folder], .zip)
        #expect(URL(fileURLWithPath: one.outputs[0]).lastPathComponent == "proyek v1.2.zip")
        let x = try await run([URL(fileURLWithPath: one.outputs[0])], .convert("folder"), out: "x")
        #expect(x.ok, "\(x.detail ?? "")")
        #expect(fm.fileExists(atPath: URL(fileURLWithPath: x.outputs[0]).appendingPathComponent("isi/a b.txt").path), "\(x.outputs)")

        let md = dir.appendingPathComponent("s.md"); try "# A\n\nteks\n".write(to: md, atomically: true, encoding: .utf8)
        let p1 = URL(fileURLWithPath: try await run([md], .convert("pdf"), out: "p1").outputs[0])
        let p2 = try copy("dua.pdf", from: p1)
        let m = try await run([p1, p2], .merge)
        #expect(m.ok, "\(m.detail ?? "")")
        #expect(PDFDocument(url: URL(fileURLWithPath: m.outputs[0]))?.pageCount == 2, "two one-page PDFs make a two-page PDF")
        #expect(busy().isEmpty, "\(busy())")
    }

    @Test func video720pNeverUpscalesAndKeepsAudio() async throws {
        defer { try? fm.removeItem(at: dir) }
        let big = dir.appendingPathComponent("hd.mp4")
        try ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=30:duration=3", "-f", "lavfi", "-i", "sine=duration=3", "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", big.path])
        let r = try await run([big], .convert("720p"), out: "o")
        #expect(r.ok && URL(fileURLWithPath: r.outputs[0]).lastPathComponent == "hd_720p.mp4", "\(r.detail ?? "")")
        #expect(probe(URL(fileURLWithPath: r.outputs[0]), "stream=width,height").contains("1280,720"))
        #expect(probe(URL(fileURLWithPath: r.outputs[0]), "stream=codec_name").contains("aac"))
        let small = try clip(), r2 = try await run([small], .convert("720p"), out: "o2")  // already 720p: stays 1280x720
        #expect(probe(URL(fileURLWithPath: r2.outputs[0]), "stream=width,height").contains("1280,720"))
    }

    // MARK: documents

    @Test func realDocumentConversions() async throws {
        defer { try? fm.removeItem(at: dir) }
        let md = dir.appendingPathComponent("catatan.md")
        try "# Judul\n\nHalo **dunia**.\n\n- satu\n- dua\n".write(to: md, atomically: true, encoding: .utf8)
        let c = center()
        func go(_ f: URL, _ t: String) async throws -> URL {
            let r = try await run([f], .convert(t), out: "\(f.deletingPathExtension().lastPathComponent)-\(t)", on: c)
            #expect(r.ok && !r.outputs.isEmpty, "\(f.lastPathComponent) -> \(t): \(r.detail ?? "")")
            let u = URL(fileURLWithPath: r.outputs[0]); #expect(size(u) > 0, "\(u.lastPathComponent) is empty")
            print("RESULT konversi \(f.pathExtension.uppercased()) -> \(t.uppercased()): \(u.lastPathComponent) \(size(u)) B")
            return u
        }
        let pdf = try await go(md, "pdf"), docx = try await go(md, "docx")
        #expect(head(pdf.path, 5) == Data("%PDF-".utf8) && head(docx.path, 2) == Data("PK".utf8))
        #expect(PDFDocument(url: pdf)?.string?.contains("Halo dunia") == true, "the text of the Markdown is in the PDF")
        let png = try await go(pdf, "png"), docx2 = try await go(pdf, "docx"), pdf2 = try await go(docx, "pdf")
        #expect(head(png.path, 4) == Data([0x89, 0x50, 0x4E, 0x47]) && head(docx2.path, 2) == Data("PK".utf8) && head(pdf2.path, 5) == Data("%PDF-".utf8))
        #expect(PDFDocument(url: pdf2)?.string?.contains("Halo") == true, "DOCX -> PDF keeps the text")
        let txt = try await go(pdf, "txt"), mdBack = try await go(pdf, "md")
        let (txtBody, mdBody) = (try String(contentsOf: txt, encoding: .utf8), try String(contentsOf: mdBack, encoding: .utf8))
        #expect(txtBody.contains("Halo") && mdBody.contains("Halo"))
        #expect(busy().isEmpty, "\(busy())")
    }

    // MARK: the whole catalog, for real

    /// Every Slice the Donut can show for a *converted* target was run against real files. `PUTARANFILE_SWEEP=1 swift test`.
    /// A target passes when at least one sample of its kind converts (a few targets are picky: PDF -> XLSX needs a table).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PUTARANFILE_SWEEP"] != nil, "slow: set PUTARANFILE_SWEEP=1"))
    func everyCatalogTargetReallyRuns() async throws {
        defer { try? fm.removeItem(at: dir) }
        func write(_ n: String, _ s: String) throws -> URL { let u = dir.appendingPathComponent(n); try s.write(to: u, atomically: true, encoding: .utf8); return u }
        func make(_ f: URL, _ t: String) async throws -> URL {
            let r = try await run([f], .convert(t), out: "mk-\(f.lastPathComponent)-\(t)"); try #require(r.ok, "making sample \(f.lastPathComponent) -> \(t): \(r.detail ?? "")")
            return URL(fileURLWithPath: r.outputs[0])
        }
        let md = try write("s.md", "# Judul\n\nHalo **dunia**.\n\n- satu\n- dua\n")
        let csv = try write("s.csv", "nama,umur,kota\nAni,20,Jakarta\nBudi,31,Bandung\n")
        let png = dir.appendingPathComponent("s.png"), jpg = dir.appendingPathComponent("s.jpg")
        try ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=192x192:rate=1:duration=1", "-frames:v", "1", png.path])
        try ffmpeg(["-i", png.path, jpg.path])
        let mp4 = dir.appendingPathComponent("s.mp4"), mov = dir.appendingPathComponent("s.mov")
        try ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=320x240:rate=15:duration=1", "-f", "lavfi", "-i", "sine=duration=1", "-c:v", "libx264", "-c:a", "aac", "-shortest", mp4.path])
        try ffmpeg(["-i", mp4.path, "-c", "copy", mov.path])
        let wav = dir.appendingPathComponent("s.wav"), mp3 = dir.appendingPathComponent("s.mp3")
        try ffmpeg(["-f", "lavfi", "-i", "sine=duration=1", wav.path]); try ffmpeg(["-i", wav.path, mp3.path])
        let pdf = try await make(md, "pdf"), tablePdf = try await make(csv, "pdf")
        let folder = dir.appendingPathComponent("zipme"); try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try "x".write(to: folder.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let zip = URL(fileURLWithPath: try await run([folder], .zip, out: "mk-zip").outputs[0])
        let samples: [FileClass: [URL]] = [
            .photo: [png, jpg], .video: [mp4, mov], .audio: [wav, mp3], .pdf: [pdf, tablePdf],
            .document: [try await make(md, "docx"), try await make(md, "epub")], .text: [md, try await make(md, "html"), try await make(md, "txt")],
            .spreadsheet: [csv, try await make(csv, "xlsx")], .presentation: [try await make(pdf, "pptx")],
            .archive: [zip, try await make(zip, "7z")],
        ]
        var failed: [String] = [], ok = 0
        for (cls, target) in FormatCatalog.all {
            var why = "no sample"
            var passed = false
            for f in samples[cls] ?? [] where FileClass.format(of: f) != target {
                let r = try await run([f], .convert(target), out: "sw-\(f.lastPathComponent)-\(target)", timeout: 60)
                if r.ok, !r.outputs.isEmpty, r.outputs.allSatisfy({ fm.fileExists(atPath: $0) }) { passed = true; break }
                why = "\(f.lastPathComponent): \(r.detail ?? "?")"
            }
            if passed { ok += 1 } else { failed.append("\(cls) -> \(target): \(why)") }
        }
        print("RESULT sweep: \(ok) target lulus, \(failed.count) gagal")
        failed.forEach { print("RESULT sweep GAGAL \($0)") }
        #expect(failed.isEmpty, "dead Slices: \(failed)")
        // Kompres ZIP / Extract / Merge / 720p have their own tests above; here the photo / pdf / audio / video Kompres per class:
        for f in [png, jpg, mp4, mov, wav, mp3, pdf] { let r = try await run([f], .compress, out: "kz-\(f.lastPathComponent)"); #expect(r.ok || (r.detail ?? "").contains("tidak lebih kecil"), "\(f.lastPathComponent): \(r.detail ?? "")") }
        #expect(busy().isEmpty, "\(busy())")
    }
}
