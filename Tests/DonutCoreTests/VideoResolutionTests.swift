import Foundation
import Testing
@testable import DonutCore

private func url(_ s: String) -> URL { URL(fileURLWithPath: s) }
private func job(_ path: String, _ a: Action, _ r: VideoResolution, level: CompressLevel = .seimbang) -> Job {
    Job(input: url(path), action: a, level: level, outputDir: url("/out"), resolution: r)
}
private func args(_ j: Job) -> [String] { Sidecar.arguments(for: j, plan: OutputNaming.plan(for: j)) }
private func value(after flag: String, in a: [String]) -> String? { a.firstIndex(of: flag).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil } }

/// The size setting: the persisted spelling, the exact size rule, the ffmpeg arguments, and which engine runs.
@Suite struct VideoResolutionTests {
    @Test func theSevenPresetsAndTheirPersistedSpelling() {
        #expect(VideoResolution.allCases.map(\.rawValue) == ["asli", "1080p", "720p", "480p", "360p", "240p", "144p"])
        #expect(VideoResolution.allCases.map(\.shortSide) == [nil, 1080, 720, 480, 360, 240, 144])
        #expect(VideoResolution.asli.title == "Asli (Tanpa ubah)" && VideoResolution.p144.title == "144p" && VideoResolution.asli.shortTitle == "Asli")
        #expect(VideoResolution.allCases.allSatisfy { !$0.hint.isEmpty })
        #expect(VideoResolution.asli.scaleFilter == nil && VideoResolution.allCases.dropFirst().allSatisfy { $0.scaleFilter != nil })
    }

    @Test func landscapeAndPortraitScaleByTheShortSide() {
        // 1920x1080 and its vertical twin
        #expect(VideoResolution.p720.outputSize(width: 1920, height: 1080) == (1280, 720))
        #expect(VideoResolution.p720.outputSize(width: 1080, height: 1920) == (720, 1280), "a vertical video is not squeezed into 405x720")
        #expect(VideoResolution.p480.outputSize(width: 1920, height: 1080) == (854, 480))
        #expect(VideoResolution.p240.outputSize(width: 1920, height: 1080) == (426, 240))
        #expect(VideoResolution.p144.outputSize(width: 1920, height: 1080) == (256, 144) && VideoResolution.p144.outputSize(width: 1080, height: 1920) == (144, 256))
        #expect(VideoResolution.p1080.outputSize(width: 3840, height: 2160) == (1920, 1080))
        #expect(VideoResolution.p144.outputSize(width: 1000, height: 1000) == (144, 144), "square")
    }

    @Test func neverUpscales() {
        #expect(VideoResolution.p720.outputSize(width: 854, height: 480) == (854, 480), "a 480p video asked for 720p stays 480p")
        #expect(VideoResolution.p1080.outputSize(width: 1280, height: 720) == (1280, 720))
        #expect(VideoResolution.p720.outputSize(width: 720, height: 1280) == (720, 1280) && VideoResolution.p480.outputSize(width: 360, height: 640) == (360, 640))
        #expect(VideoResolution.asli.outputSize(width: 853, height: 479) == (853, 479), "Asli does not even trim an odd size: no filter runs")
    }

    @Test func bothSidesAreAlwaysEven() {
        var odd = 0
        for r in VideoResolution.allCases.dropFirst() {
            for (w, h) in [(853, 479), (479, 853), (301, 201), (1921, 1081), (3, 5), (2, 2), (1, 1), (1440, 1080), (1366, 768), (720, 1281), (1999, 2001)] {
                let o = r.outputSize(width: w, height: h)
                if o.width % 2 != 0 || o.height % 2 != 0 || o.width < 2 || o.height < 2 { odd += 1 }
                #expect(o.width <= max(w, 2) && o.height <= max(h, 2), "\(r) never grows \(w)x\(h)")
                if let t = r.shortSide, min(w, h) > t { #expect(min(o.width, o.height) <= t, "\(r) \(w)x\(h) → \(o)") }
            }
        }
        #expect(odd == 0)
        #expect(VideoResolution.p144.outputSize(width: 301, height: 201) == (216, 144) && VideoResolution.p720.outputSize(width: 853, height: 479) == (852, 478))
    }

    @Test func theScaleFilterIsOneFormulaWithEvenSquarePixels() {
        let f = VideoResolution.p720.scaleFilter!
        #expect(f == "scale=w='max(2,if(lte(min(iw,ih),720),trunc(iw/2)*2,round(iw*720/min(iw,ih)/2)*2))':h='max(2,if(lte(min(iw,ih),720),trunc(ih/2)*2,round(ih*720/min(iw,ih)/2)*2))':flags=lanczos,setsar=1")
        #expect(VideoResolution.p144.scaleFilter!.contains("iw*144/min(iw,ih)") && VideoResolution.p144.scaleFilter!.hasSuffix(",setsar=1"))
        #expect(!f.contains("-2:"), "no -2 shortcut: both sides come from the same rule")
    }

    // MARK: kompres

    @Test func asliTouchesNothingAndKeepsTheOldVideoArguments() {
        let a = args(job("/x/a.mov", .compress, .asli))
        #expect(!a.contains("-vf") && value(after: "-c:a", in: a) == "copy" && value(after: "-c:v", in: a) == "libx264" && value(after: "-crf", in: a) == "26")
        #expect(a.last?.hasSuffix("a_compressed.mp4") == true && a.contains("+faststart"))
    }

    @Test func kompresVideoGetsTheSizeFilterFromSeimbangDownToKuat() {
        for r in [VideoResolution.p1080, .p720, .p480, .p360, .p240, .p144] {
            let a = args(job("/x/a.mkv", .compress, r))
            #expect(value(after: "-vf", in: a) == r.scaleFilter && a.last?.hasSuffix("a_compressed_\(r.rawValue).mp4") == true, "\(r)")
        }
        #expect(value(after: "-crf", in: args(job("/x/a.mp4", .compress, .p480, level: .kuat))) == "32", "the level still decides the quality")
    }

    @Test func audioIsCopiedUntilTheSizeIsVerySmall() {
        for r in [VideoResolution.asli, .p1080, .p720, .p480, .p360] {
            let a = args(job("/x/a.mp4", .compress, r))
            #expect(value(after: "-c:a", in: a) == "copy" && !a.contains("-b:a"), "\(r)")
        }
        let a240 = args(job("/x/a.mp4", .compress, .p240)), a144 = args(job("/x/a.mp4", .compress, .p144))
        #expect(value(after: "-c:a", in: a240) == "aac" && value(after: "-b:a", in: a240) == "96k" && value(after: "-ac", in: a240) == "2")
        #expect(value(after: "-c:a", in: a144) == "aac" && value(after: "-b:a", in: a144) == "64k" && value(after: "-ac", in: a144) == "2")
    }

    @Test func theSizeOnlyAppliesToVideoNotToPhotosOrAudio() {
        for p in ["/x/a.jpg", "/x/a.png", "/x/a.mp3", "/x/a.pdf"] {
            let j = job(p, .compress, .p144)
            #expect(!Compress.resizes(j) && !args(j).contains("-vf") && j.title == "Kompres · Seimbang", "\(p)")
        }
        #expect(Job(input: url("/x/a.png"), action: .compress, resolution: .p144).engine == job("/x/a.png", .compress, .asli).engine)
    }

    // MARK: konversi

    @Test func asliConversionsStayWithFileeAndASizeMovesVideoTargetsToFfmpeg() {
        for f in ["mp4", "mov", "mkv", "webm"] {
            #expect(job("/x/a.avi", .convert(f), .asli).engine == .filee, "\(f) at Asli: filee, as in v0.4.0")
            #expect(job("/x/a.avi", .convert(f), .p480).engine == .ffmpeg, "\(f) at 480p: filee has no size option")
        }
        #expect(job("/x/a.mp4", .convert("gif"), .p480).engine == .filee && job("/x/a.mp4", .convert("mp3"), .p144).engine == .filee && job("/x/a.mp4", .convert("m4a"), .p144).engine == .filee)
        #expect(job("/x/a.png", .convert("webp"), .p144).engine == .filee && job("/x/a.pdf", .convert("png"), .p144).engine == .filee)
        #expect(job("/x/a.mp4", .removeBG(.video), .p144).engine == .rembg && !args(job("/x/a.mp4", .removeBG(.video), .p144)).contains("-vf"), "Remove BG Video keeps the original size")
    }

    @Test func eachContainerGetsItsOwnEncoderAndOptions() {
        let mp4 = args(job("/x/a.avi", .convert("mp4"), .p480)), mov = args(job("/x/a.avi", .convert("mov"), .p480))
        let mkv = args(job("/x/a.avi", .convert("mkv"), .p480)), webm = args(job("/x/a.avi", .convert("webm"), .p480, level: .kuat))
        #expect(value(after: "-c:v", in: mp4) == "libx264" && mp4.contains("+faststart") && mp4.last?.hasSuffix("a_480p.mp4") == true)
        #expect(value(after: "-c:v", in: mov) == "libx264" && mov.contains("+faststart") && mov.last?.hasSuffix("a_480p.mov") == true)
        #expect(value(after: "-c:v", in: mkv) == "libx264" && !mkv.contains("-movflags") && mkv.last?.hasSuffix("a_480p.mkv") == true, "matroska has no movflags")
        #expect(value(after: "-c:v", in: webm) == "libvpx-vp9" && value(after: "-crf", in: webm) == "38" && value(after: "-b:v", in: webm) == "0")
        #expect(value(after: "-c:a", in: webm) == "libopus" && value(after: "-b:a", in: webm) == "128k", "WebM takes Opus only")
        let tiny = args(job("/x/a.avi", .convert("webm"), .p144))
        #expect(value(after: "-c:a", in: tiny) == "libopus" && value(after: "-b:a", in: tiny) == "64k")
        for a in [mp4, mov, mkv, webm] { #expect(value(after: "-vf", in: a) == VideoResolution.p480.scaleFilter && value(after: "-pix_fmt", in: a) == "yuv420p") }
    }

    @Test func the720pTargetIsAlwaysSeventyTwentyWhateverThePreference() {
        for r in [VideoResolution.asli, .p144, .p1080] {
            let a = args(job("/x/a.mp4", .convert("720p"), r))
            #expect(value(after: "-vf", in: a) == VideoResolution.p720.scaleFilter && a.last?.hasSuffix("a_720p.mp4") == true && value(after: "-c:a", in: a) == "copy", "\(r)")
        }
    }

    @Test func titlesAndSlicesSayTheSizeOnlyWhenItApplies() {
        #expect(job("/x/a.mp4", .compress, .p480).title == "Kompres · Seimbang · 480p" && job("/x/a.mp4", .compress, .asli).title == "Kompres · Seimbang")
        #expect(job("/x/a.avi", .convert("mp4"), .p240).title == "Ke MP4 · 240p" && job("/x/a.mp4", .convert("gif"), .p240).title == "Ke GIF")
        var s = AppSettings(profile: .full); s.videoResolution = .p360
        let a = SlicePlanner.slices(side: .a, files: [url("/x/a.mov")], settings: s)
        #expect(a.first { $0.id == "compress" }?.detail == "Tingkat: Seimbang · 360p")
        #expect(a.first { $0.id == "convert-mp4" }?.detail == "Ukuran: 360p" && a.first { $0.id == "convert-gif" }?.detail == nil && a.first { $0.id == "convert-mp3" }?.detail == nil)
        #expect(SlicePlanner.slices(side: .a, files: [url("/x/a.jpg")], settings: s).first { $0.id == "compress" }?.detail == "Tingkat: Seimbang", "photos are not resized")
        let asli = SlicePlanner.slices(side: .a, files: [url("/x/a.mov")], settings: AppSettings(profile: .full))
        #expect(asli.first { $0.id == "compress" }?.detail == "Tingkat: Seimbang" && asli.allSatisfy { $0.id == "bg-video" || $0.detail == nil || $0.id == "compress" })
    }

    // MARK: settings

    @Test func theDefaultIsAsliAndTheChoiceSurvivesARestart() {
        func suite() -> UserDefaults { UserDefaults(suiteName: "pf-res-\(UUID().uuidString)")! }
        #expect(AppSettings().videoResolution == .asli && AppSettings.load(suite()).videoResolution == .asli, "an upgrade changes nothing for an existing user")
        let d = suite()
        var s = AppSettings(); s.videoResolution = .p144; s.save(d)
        #expect(d.string(forKey: "videoResolution") == "144p" && AppSettings.load(d).videoResolution == .p144)
        for r in VideoResolution.allCases { var x = AppSettings(); x.videoResolution = r; x.save(d); #expect(AppSettings.load(d).videoResolution == r) }
        d.set("8k", forKey: "videoResolution")
        #expect(AppSettings.load(d).videoResolution == .asli, "an unknown spelling falls back to Asli")
        // an old settings store (v0.4.0 never wrote the key) reads Asli and keeps every other value
        let old = suite(); old.set("kuat", forKey: "compressLevel")
        #expect(AppSettings.load(old).videoResolution == .asli && AppSettings.load(old).compress == .kuat)
    }

    @MainActor @Test func theSizeReachesEveryVideoJobFromSettings() {
        let c = JobCenter(store: RecentStore(url: nil), maxActive: 0) { _, _ in ProcessRunner(executable: "/usr/bin/true") }
        var s = AppSettings(); s.videoResolution = .p240
        c.submit([url("/x/a.mp4"), url("/x/b.mov")], action: .compress, preset: .hevcAlpha, settings: s)
        c.submit([url("/x/c.avi")], action: .convert("mp4"), preset: .hevcAlpha, settings: s)
        #expect(c.jobs.count == 3 && c.jobs.allSatisfy { $0.resolution == .p240 && $0.engine == .ffmpeg })
    }
}
