import CoreGraphics
import Foundation
import Testing
@testable import DonutCore

@Suite struct DonutTests {
    @Test func springSettlesAndIsFrameRateIndependent() {
        func run(fps: Double) -> Spring {
            var s = Spring(value: 0, target: 1)
            for _ in 0..<Int(fps * 1.5) { s.step(1 / fps) }
            return s
        }
        for fps in [30.0, 60, 120] {
            let s = run(fps: fps)
            #expect(s.isSettled && s.value == 1, "fps \(fps)")
        }
        var s = Spring(value: 0, target: 1), peak = 0.0
        for _ in 0..<120 { s.step(1 / 60); peak = max(peak, s.value) }
        #expect(peak > 1.0 && peak < 1.12)  // a slight, springy overshoot, not a wobble
    }

    @Test func renderLoopRunsOnlyWhileAnimating() {
        var d = DonutState()
        #expect(!d.needsFrames && !d.panelOnScreen)  // idle: nothing to draw

        d.show(media: .photo, fileCount: 1)
        #expect(d.needsFrames && d.panelOnScreen)
        for _ in 0..<90 { d.step(1 / 60) }
        #expect(!d.needsFrames && d.panelOnScreen && d.appearValue == 1)  // shown and still: on-demand draws only

        d.hide()
        #expect(d.needsFrames && d.panelOnScreen)  // animates out first
        for _ in 0..<90 { d.step(1 / 60) }
        #expect(!d.needsFrames && !d.panelOnScreen && d.appearValue == 0)  // hidden: loop must be off
    }

    @Test func flipTogglesSidesAndDebouncesScroll() {
        var d = DonutState()
        d.flipSide()
        #expect(d.side == .a)  // hidden: ignored

        d.show(media: .video, fileCount: 2)
        d.flipSide()
        #expect(d.side == .b && d.flip.target == 1)
        d.scroll(10); d.scroll(10)
        #expect(d.side == .b)  // cooldown: momentum burst does not flip back
        for _ in 0..<60 { d.step(1 / 60) }
        d.scroll(10)
        #expect(d.side == .a && d.flip.target == 0)
        d.scroll(0.5); for _ in 0..<60 { d.step(1 / 60) }
        d.scroll(0.5)
        #expect(d.side == .a)  // tiny scroll is ignored
        d.show(media: .photo, fileCount: 1)
        #expect(d.side == .a && d.flipValue == 0)  // each appearance starts on side A
    }

    @Test func hoverAnimatesThenSettlesAndReduceMotionSnaps() {
        var d = DonutState()
        d.show(media: .photo, fileCount: 1)
        for _ in 0..<90 { d.step(1 / 60) }
        d.setHover(0)
        #expect(d.hover == 0 && d.needsFrames)
        for _ in 0..<90 { d.step(1 / 60) }
        #expect(!d.needsFrames && d.hoverT.value == 1)
        d.setHover(nil); d.flipSide()
        d.settleNow()
        #expect(!d.needsFrames && d.flipValue == 1 && d.hoverT.value == 0)
        d.hide(); d.settleNow()
        #expect(!d.panelOnScreen && d.appearValue == 0)
    }

    @Test func hitTestsSlicesClockwiseFromTop() {
        let c = CGPoint(x: 100, y: 100)
        func hit(_ dx: Double, _ dy: Double, _ n: Int) -> Int? {
            SlicePlanner.hit(point: CGPoint(x: 100 + dx, y: 100 + dy), center: c, inner: 40, outer: 100, count: n)
        }
        #expect([hit(0, 70, 4), hit(70, 0, 4), hit(0, -70, 4), hit(-70, 0, 4)] == [0, 1, 2, 3])
        #expect([hit(0, 70, 3), hit(60, -35, 3), hit(-60, -35, 3)] == [0, 1, 2])
        #expect(hit(0, 70, 2) == 0 && hit(0, -70, 2) == 1 && hit(5, 70, 1) == 0)
        #expect(hit(10, 10, 4) == nil && hit(0, 120, 4) == nil)  // hole and outside
        #expect(hit(0, 70, 0) == nil)
    }

    /// The catalog table is read with the biggest pack (`.full`): which pack shows Remove BG for what is `EnginePackTests`' business.
    private func titles(_ side: Side, _ names: [String], settings: AppSettings = AppSettings(profile: .full)) -> [String] {
        SlicePlanner.slices(side: side, files: names.map { URL(fileURLWithPath: "/x/\($0)") }, settings: settings).map(\.title)
    }

    /// The table of Milestone 4: pinned actions first, then the conversions, the file's own format never among them.
    @Test func slicesAreChosenPerKindOfFile() {
        func t(_ side: Side, _ names: String...) -> [String] { titles(side, names) }
        // photo
        #expect(t(.a, "a.png") == ["Remove BG", "Kompres", "JPG", "WEBP", "PDF"] && t(.a, "a.jpeg") == ["Remove BG", "Kompres", "PNG", "WEBP", "PDF"])
        #expect(t(.b, "a.png") == ["AVIF", "ICO", "TIFF", "HEIC", "BMP", "GIF"])
        #expect(t(.a, "a.gif") == ["Remove BG", "PNG", "JPG", "WEBP", "PDF"], "a GIF has no Kompres: nothing worth shrinking")
        // video: one Remove BG (the format is a Pengaturan), then Kompres
        #expect(t(.a, "a.mp4") == ["Remove BG", "Kompres", "GIF", "MP3", "MOV"] && t(.a, "a.mov") == ["Remove BG", "Kompres", "MP4", "GIF", "MP3"])
        #expect(t(.a, "a.mkv") == ["Remove BG", "Kompres", "MP4", "GIF", "MP3", "MOV"] && t(.b, "a.mp4") == ["WEBM", "M4A", "MKV", "720p"])
        // PDF: Merge only for more than one
        #expect(t(.a, "a.pdf") == ["Kompres", "PNG", "JPG", "DOCX", "TXT"] && t(.b, "a.pdf") == ["PPTX", "XLSX", "TIFF", "MD", "HTML", "EPUB"])
        #expect(t(.a, "a.pdf", "b.pdf") == ["Kompres", "Merge", "PNG", "JPG", "DOCX", "TXT"] && !t(.a, "a.pdf").contains("Merge"))
        // documents
        #expect(t(.a, "a.docx") == ["PDF", "TXT", "HTML", "EPUB"] && t(.b, "a.docx") == ["MD", "PNG", "JPG"])
        #expect(t(.a, "a.md") == ["PDF", "DOCX", "HTML", "TXT"] && t(.b, "a.md") == ["EPUB"])
        #expect(t(.a, "a.txt") == ["PDF", "DOCX", "HTML"] && t(.b, "a.txt") == ["EPUB", "MD"])
        #expect(t(.a, "a.xlsx") == ["PDF", "CSV", "JSON"] && t(.a, "a.csv") == ["PDF", "XLSX", "JSON"] && t(.b, "a.csv") == ["HTML", "TSV"])
        #expect(t(.a, "a.pptx") == ["PDF", "PNG", "JPG", "DOCX"] && t(.b, "a.pptx") == ["MD", "HTML", "TXT"])
        // audio and archives
        #expect(t(.a, "a.mp3") == ["Kompres", "WAV", "M4A", "FLAC"] && t(.b, "a.mp3") == ["OPUS", "AAC", "AIFF"])
        #expect(t(.a, "a.zip") == ["Extract", "7Z", "TAR.GZ"] && t(.a, "a.7z") == ["Extract", "ZIP", "TAR.GZ"])
        #expect(t(.a, "a.tar.gz") == ["Extract", "ZIP", "7Z"], ".tar.gz is the TAR.GZ format, not \"gz\"")
        // no built-in target in filee (they need LibreOffice / Pandoc): no Donut instead of dead Slices
        for dead in ["a.doc", "a.rtf", "a.odt", "a.ppt", "a.odp", "a.xyz"] { #expect(t(.a, dead).isEmpty && t(.b, dead).isEmpty, "\(dead)") }
    }

    @Test func mixedSelectionsAndFoldersGetWhatAppliesToAll() throws {
        #expect(titles(.a, ["a.png", "b.pdf"]) == ["Remove BG", "Kompres ZIP"] && titles(.b, ["a.png", "b.pdf"]).isEmpty)
        #expect(titles(.a, ["a.png", "b.mov"]) == ["BG Foto", "BG Video", "Kompres ZIP"])
        #expect(titles(.a, ["a.pdf", "b.xyz"]) == ["Kompres ZIP"])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pf-folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        #expect(SlicePlanner.slices(side: .a, files: [dir], settings: AppSettings()).map(\.title) == ["Kompres ZIP"])
    }

    @Test func kompresShowsTheDefaultLevelAndRemoveBGItsSetting() {
        let s = AppSettings(edge: .ketat, video: .mp4Green, compress: .kuat, profile: .full)
        let a = SlicePlanner.slices(side: .a, files: [URL(fileURLWithPath: "/x/a.mov")], settings: s)
        #expect(a.first { $0.id == "compress" }?.detail == "Tingkat: Kuat" && a.first { $0.id == "bg-video" }?.detail == "Format: MP4 Green")
        #expect(a.first?.action == .removeBG(.video) && a.first?.preset == .mp4Green && a.allSatisfy(\.enabled))
        #expect(Set(a.map(\.id)).count == a.count)
        #expect((FileClass.of(URL(fileURLWithPath: "/x/a.JPG")), FileClass.of(URL(fileURLWithPath: "/x/a.xyz"))) == (.photo, nil))
    }

    @Test func mostChosenTargetsMoveUpToSideA() {
        var u = FormatUsage()
        #expect(FormatCatalog.targets(for: .photo, ext: "png", usage: u).a == ["jpg", "webp", "pdf"])
        for _ in 0..<3 { u.record(.photo, "avif") }
        u.record(.photo, "ico")
        let t = FormatCatalog.targets(for: .photo, ext: "png", usage: u)
        #expect(t.a == ["avif", "ico", "jpg"] && t.b == ["webp", "pdf", "tiff", "heic", "bmp", "gif"], "Side A keeps its size; nothing is lost")
        #expect(FormatCatalog.targets(for: .photo, ext: "avif", usage: u).a.first == "ico", "the source format is still excluded")
        #expect(FormatCatalog.targets(for: .video, ext: "mp4", usage: u).a == ["gif", "mp3", "mov"], "counts are per kind of file")
        // through the planner: Remove BG and Kompres stay pinned in front
        var s = AppSettings(); s.usage = u
        #expect(titles(.a, ["a.png"], settings: s) == ["Remove BG", "Kompres", "AVIF", "ICO", "JPG"])
    }

    @Test func usageAndCompressLevelSurviveARestart() {
        let d = UserDefaults(suiteName: "pf-test-\(UUID().uuidString)")!
        #expect(AppSettings.load(d).compress == .seimbang, "default is Seimbang")
        var s = AppSettings(compress: .kuat); s.usage.record(.pdf, "docx"); s.usage.record(.pdf, "docx")
        s.save(d)
        let back = AppSettings.load(d)
        #expect(back.compress == .kuat && back.usage.count(.pdf, "docx") == 2 && back.usage.count(.pdf, "png") == 0 && back == s)
    }

    @Test func ringShrinksForFewSlicesAndFitsThePanel() {
        let one = DonutGeometry.radii(count: 1), six = DonutGeometry.radii(count: 6)
        #expect(one.outer < 80 && six.outer <= 122 && one.outer < six.outer && one.inner < six.inner)
        #expect(DonutGeometry.radii(count: 0) == one && DonutGeometry.radii(count: 9) == six)
        for n in 1...6 { let r = DonutGeometry.radii(count: n); #expect(r.outer + 34 <= DonutGeometry.size / 2) }  // room for the caption below
    }

    @Test func sliceShapeMatchesTheHitTestAndLeavesTheHoleClear() {
        for n in 1...6 {
            let r = DonutGeometry.radii(count: n), mid = (r.inner + r.outer) / 2
            #expect(SliceShape.distance(x: 0, y: mid, count: n, inner: r.inner, outer: r.outer) < -5, "slice 0 centre, n=\(n)")
            #expect(SliceShape.distance(x: 0, y: 0, count: n, inner: r.inner, outer: r.outer) > 5, "the hole is outside any slice, n=\(n)")
            #expect(SliceShape.distance(x: 0, y: r.outer + 8, count: n, inner: r.inner, outer: r.outer) > 5, "beyond the ring, n=\(n)")
            if n > 1 {  // the gap between slice 0 and slice 1 is outside both
                let a = Double.pi / Double(n)
                #expect(SliceShape.distance(x: mid * sin(a), y: mid * cos(a), count: n, inner: r.inner, outer: r.outer) > 0, "gap, n=\(n)")
            }
        }
    }
}

@Suite struct DonutDropTests {
    @Test func aDropCanUndoTheHideThatTheMouseUpStarted() {
        var d = DonutState()
        d.cancelHide()
        #expect(!d.isVisible && !d.panelOnScreen)  // never shown: nothing to undo
        d.show(media: .photo, fileCount: 1)
        for _ in 0..<90 { d.step(1 / 60) }
        d.hide()  // mouse-up
        d.step(1 / 60)
        #expect(d.panelOnScreen && !d.isVisible)  // fading out
        d.cancelHide()  // the drop arrives
        for _ in 0..<90 { d.step(1 / 60) }
        #expect(d.isVisible && d.appearValue == 1)
        d.hide(); for _ in 0..<90 { d.step(1 / 60) }
        d.cancelHide()
        #expect(!d.panelOnScreen)  // fully gone: cannot be resurrected
    }
}
