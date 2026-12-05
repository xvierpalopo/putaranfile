import Foundation
import Testing
@testable import DonutCore

private func file(_ name: String) -> URL { URL(fileURLWithPath: "/x/\(name)") }
private let photo = file("a.jpg"), video = file("a.mp4")

/// v0.4.0: Remove BG is offered only where the chosen pack AND an installed engine allow it.
@Suite struct RemoveBGVisibilityTests {
    private func hasBG(_ f: URL, _ tier: StorageProfile, installed: InstalledEngines = .all, side: Side = .a) -> Bool {
        let s = AppSettings(profile: tier)
        return SlicePlanner.slices(side: side, files: [f], settings: s, access: .resolve(tier: tier, installed: installed)).contains { if case .removeBG = $0.action { true } else { false } }
    }

    @Test func everyPackTimesEveryKindOfFile() {
        // pack            photo  video
        // Konversi saja   no     no
        // + Remove BG Foto yes    no
        // + Foto & Video   yes    yes
        let table: [(StorageProfile, Bool, Bool)] = [(.core, false, false), (.photo, true, false), (.full, true, true)]
        for (tier, wantPhoto, wantVideo) in table {
            #expect(hasBG(photo, tier) == wantPhoto, "foto @ \(tier.title)")
            #expect(hasBG(video, tier) == wantVideo, "video @ \(tier.title)")
            #expect(!hasBG(photo, tier, side: .b) && !hasBG(video, tier, side: .b), "Side B never holds Remove BG")
            #expect(RemoveBGAccess.tier(tier) == RemoveBGAccess(photo: wantPhoto, video: wantVideo))
        }
    }

    @Test func aPackWhoseEngineIsNotInstalledShowsNothingForIt() {
        // the pack allows it but the files are not there yet: no Slice that would fail with "mesin belum terpasang"
        #expect(!hasBG(photo, .photo, installed: InstalledEngines(photo: false, video: false)))
        #expect(!hasBG(video, .full, installed: InstalledEngines(photo: true, video: false)) && hasBG(photo, .full, installed: InstalledEngines(photo: true, video: false)))
        // and the other way round: files on disk do not bring Remove BG back into a smaller pack
        #expect(!hasBG(video, .photo, installed: .all) && !hasBG(photo, .core, installed: .all))
        #expect(RemoveBGAccess.resolve(tier: .full, installed: .all) == .all && RemoveBGAccess.resolve(tier: .core, installed: .all) == .none)
    }

    @Test func theSliceFollowsThePackWithoutMovingTheOthers() {
        func titles(_ f: [URL], _ tier: StorageProfile) -> [String] {
            SlicePlanner.slices(side: .a, files: f, settings: AppSettings(profile: tier), access: .resolve(tier: tier, installed: .all)).map(\.title)
        }
        #expect(titles([photo], .core) == ["Kompres", "PNG", "WEBP", "PDF"] && titles([photo], .photo) == ["Remove BG", "Kompres", "PNG", "WEBP", "PDF"])
        #expect(titles([video], .photo) == ["Kompres", "GIF", "MP3", "MOV"] && titles([video], .full) == ["Remove BG", "Kompres", "GIF", "MP3", "MOV"])
        // a mixed pick offers each kind only where its engine is
        #expect(titles([photo, video], .full) == ["BG Foto", "BG Video", "Kompres ZIP"])
        #expect(titles([photo, video], .photo) == ["BG Foto", "Kompres ZIP"])
        #expect(titles([photo, video], .core) == ["Kompres ZIP"])
        // a single GIF is a photo for Remove BG, and still hidden in Konversi saja
        #expect(titles([file("a.gif")], .core) == ["PNG", "JPG", "WEBP", "PDF"])
    }

    @Test func withoutAnExplicitAccessThePackAloneDecides() {
        let s = AppSettings(profile: .photo)
        #expect(SlicePlanner.slices(side: .a, files: [video], settings: s).first?.id == "compress")
        #expect(SlicePlanner.slices(side: .a, files: [photo], settings: s).first?.id == "bg-photo")
    }

    @Test func theDonutEditorStillListsEverySlice() {
        let core = AppSettings(profile: .core)
        #expect(DonutCategory.foto.editorSlices(side: .a, settings: core).contains { $0.id == "bg-photo" })
        #expect(DonutCategory.video.editorSlices(side: .a, settings: core).contains { $0.id == "bg-video" })
    }

    @Test func theReasonIsSaidInWords() {
        #expect(RemoveBGAccess.whyNot(.video, tier: .photo, installed: .all)?.contains("+ Foto & Video") == true)
        #expect(RemoveBGAccess.whyNot(.photo, tier: .core, installed: .all)?.contains("+ Remove BG Foto") == true)
        #expect(RemoveBGAccess.whyNot(.video, tier: .full, installed: InstalledEngines(photo: true, video: false))?.contains("Siapkan Engine") == true)
        #expect(RemoveBGAccess.whyNot(.photo, tier: .photo, installed: .all) == nil && RemoveBGAccess.whyNot(.video, tier: .full, installed: .all) == nil)
    }

    @Test func installedEnginesComeFromWhatIsReallyOnDisk() throws {
        let home = try tmp("installed"); defer { try? FileManager.default.removeItem(at: home) }
        let env = ["PUTARANFILE_HOME": home.path]
        #expect(Setup.installedEngines(env: env) == InstalledEngines(photo: false, video: false))
        try fakeHome(home)
        #expect(Setup.installedEngines(env: env) == .all)
        try FileManager.default.removeItem(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/torch"))
        #expect(Setup.installedEngines(env: env) == InstalledEngines(photo: true, video: false), "PyTorch gone: photo still works, video does not")
    }
}

/// The two-step confirmation before a smaller pack is allowed to touch the AI files.
@Suite struct PackChangeTests {
    private let video = PackChange.Disk(video: 1_170_000_000, photo: 0)
    private let both = PackChange.Disk(video: 1_170_000_000, photo: 1_100_000_000)

    private func ask(_ from: StorageProfile, _ to: StorageProfile, _ d: PackChange.Disk) -> PackChange.Step? {
        if case .ask(let s) = PackChange.start(current: from, target: to, disk: d) { s } else { nil }
    }

    @Test func movingUpOrStayingNeverAsks() {
        for (from, to) in [(StorageProfile.core, StorageProfile.photo), (.photo, .full), (.core, .full), (.photo, .photo), (.full, .full)] {
            #expect(PackChange.start(current: from, target: to, disk: both) == .apply(to), "\(from) → \(to)")
        }
    }

    @Test func movingDownWithNothingOnDiskJustSwitches() {
        // everything lives inside the app package (nothing in app data to lose), or the bigger parts were never downloaded
        #expect(PackChange.start(current: .full, target: .photo, disk: PackChange.Disk(video: 0, photo: 0)) == .apply(.photo))
        #expect(PackChange.start(current: .photo, target: .core, disk: PackChange.Disk(video: 0, photo: 0)) == .apply(.core))
        #expect(PackChange.start(current: .full, target: .photo, disk: PackChange.Disk(video: 0, photo: 500)) == .apply(.photo), "photo parts are kept by Foto & Video → Foto")
    }

    @Test func theFirstQuestionNamesWhatIsOnDiskWithItsRealSize() throws {
        let toPhoto = try #require(ask(.full, .photo, both)), p = toPhoto.plan
        #expect(toPhoto == .keepOrDelete(p) && p.from == .full && p.to == .photo)
        #expect(p.components.map(\.kind) == [.video] && p.components[0].bytes == 1_170_000_000 && p.components[0].title == "AI Hapus Latar Video (MatAnyone · PyTorch)")
        #expect(!p.includesPhoto && p.bytes == 1_170_000_000, "Foto stays: only the Video engine is on the table")

        let toCore = try #require(ask(.full, .core, both)).plan
        #expect(toCore.components.map(\.kind) == [.video, .photo] && toCore.bytes == 2_270_000_000 && toCore.includesPhoto)
        let photoToCore = try #require(ask(.photo, .core, both)).plan
        #expect(photoToCore.components.map(\.kind) == [.video, .photo], "a kept video AI counts too when the pack drops to Konversi saja")
        #expect(try #require(ask(.photo, .core, PackChange.Disk(video: 0, photo: 900))).plan.components.map(\.kind) == [.photo])
    }

    @Test func keepingTheFilesSwitchesAndDeletesNothing() throws {
        let step = try #require(ask(.full, .photo, video))
        let r = PackChange.reduce(step, .keep)
        #expect(r.next == nil && r.effect == .apply(.photo))
    }

    @Test func cancelOnTheFirstQuestionChangesNothing() throws {
        let r = PackChange.reduce(try #require(ask(.full, .core, both)), .cancel)
        #expect(r.next == nil && r.effect == .abort)
    }

    @Test func cancelOnTheFinalQuestionAbortsEverythingToo() throws {
        let second = PackChange.reduce(try #require(ask(.full, .core, both)), .askDelete)
        guard case .confirmDelete(let plan)? = second.next else { Issue.record("Hapus File AI… must lead to the second question"); return }
        #expect(second.effect == nil && plan.to == .core)
        let r = PackChange.reduce(.confirmDelete(plan), .cancel)
        #expect(r.next == nil && r.effect == .abort, "nothing deleted, pack unchanged")
    }

    @Test func onlyTheSecondYesDeletes() throws {
        let first = try #require(ask(.full, .photo, video))
        // one click on "Hapus File AI…" is a question, never a deletion
        #expect(PackChange.reduce(first, .askDelete).effect == nil)
        // a "confirm" that skips the first question is ignored, whatever the UI did
        #expect(PackChange.reduce(first, .confirmDelete) == (first, nil))
        let second = try #require(PackChange.reduce(first, .askDelete).next)
        #expect(PackChange.reduce(second, .keep) == (second, nil) && PackChange.reduce(second, .askDelete) == (second, nil), "not part of the final question")
        let end = PackChange.reduce(second, .confirmDelete)
        #expect(end.next == nil && end.effect == .deleteThenApply(first.plan, .photo))
    }

    @Test func deletingVideoLeavesPhotoAndDeletingPhotoTakesAllAI() throws {
        let home = try tmp("pack-delete"); defer { try? FileManager.default.removeItem(at: home) }
        try fakeHome(home)
        let env = ["PUTARANFILE_HOME": home.path], fm = FileManager.default
        let site = home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages")
        try fm.createDirectory(at: site.appendingPathComponent("torch"), withIntermediateDirectories: true)
        try Data(count: 4096).write(to: site.appendingPathComponent("torch/lib.bin"))
        let usage = Storage.usage(env: env)
        let disk = PackChange.Disk(usage)
        #expect(disk.video >= 141_199_924 + 4096 && disk.photo >= 972_666_916, "the dialog shows these numbers, measured on disk")
        let light = Storage.packDisk(env: env)  // what the dialog really measures (it skips the app package and filee)
        #expect(light == disk, "the light measurement and the full usage agree: \(light) vs \(disk)")

        let toPhoto = try #require(ask(.full, .photo, disk)).plan
        try PackChange.delete(toPhoto, env: env)
        #expect(!fm.fileExists(atPath: site.appendingPathComponent("torch").path) && !fm.fileExists(atPath: home.appendingPathComponent("smart-rembg/models/matanyone").path))
        #expect(Setup.installedEngines(env: env) == InstalledEngines(photo: true, video: false), "Remove BG Foto keeps working")
        #expect(Storage.usage(env: env).video == 0, "the freed space is real")

        let toCore = try #require(ask(.photo, .core, PackChange.Disk(Storage.usage(env: env)))).plan
        try PackChange.delete(toCore, env: env)
        #expect(Setup.installedEngines(env: env) == .none)
        #expect(Setup.status(env: env, profile: .core).ok(.filee), "conversions keep working")
    }

    @Test func aLinkedCheckoutIsNeverDeletedAndTheErrorSurfaces() throws {
        let dir = try tmp("pack-linked"); defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default, dev = dir.appendingPathComponent("dev/smart-rembg")
        try fm.createDirectory(at: dev.appendingPathComponent("vendor/MatAnyone"), withIntermediateDirectories: true)
        let home = dir.appendingPathComponent("home"); try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent("smart-rembg"), withDestinationURL: dev)
        let plan = try #require(ask(.full, .photo, video)).plan
        #expect(throws: SetupError.self) { try PackChange.delete(plan, env: ["PUTARANFILE_HOME": home.path]) }
        #expect(fm.fileExists(atPath: dev.appendingPathComponent("vendor/MatAnyone").path))
    }
}

private extension InstalledEngines { static let none = InstalledEngines(photo: false, video: false) }

@Suite struct EnginePartTitleTests {
    @Test func theStatusTableNamesMatchTheStatusItems() {
        let items = Setup.status(env: ["PUTARANFILE_HOME": "/nonexistent-putaranfile"], profile: .full).items
        #expect(items.map(\.part) == EnginePart.allCases, "the table lists all five parts, in this order")
        for i in items { #expect(i.title == i.part.title) }
        #expect(Set(Setup.status(env: ["PUTARANFILE_HOME": "/nonexistent-putaranfile"], profile: .core).items.map(\.part)).isSubset(of: Set(EnginePart.allCases)))
    }
}

/// The status table of Engine & Tentang: five rows by function, always the same five, whatever the pack.
@Suite struct EngineRowTests {
    private func rows(_ p: StorageProfile, _ env: Runtime.Env) -> [EngineRow] { Setup.rows(status: Setup.status(env: env, profile: p), profile: p, env: env) }
    private let size: (Int64) -> String = { "\($0 / 1_000_000) MB" }

    @Test func theTitlesAreTheOnesTheUserSees() {
        #expect(EngineRow.Kind.allCases.map { EngineRow(kind: $0, state: .outside, fix: nil).title } == [
            "Konverter file (filee)", "FFmpeg (video & audio)", "Python 3.12 (runtime AI)", "AI Hapus Latar Foto (BiRefNet)", "AI Hapus Latar Video (MatAnyone · PyTorch)"])
        #expect(EngineRow.Kind.allCases.map { EngineRow(kind: $0, state: .outside, fix: nil).shortTitle } == ["Konverter file", "FFmpeg", "Python 3.12", "AI Hapus Latar Foto", "AI Hapus Latar Video"])
    }

    @Test func everyPackListsTheSameFiveRowsInTheSameOrder() throws {
        let home = try tmp("rows-order"); defer { try? FileManager.default.removeItem(at: home) }
        let env = ["PUTARANFILE_HOME": home.path]
        for p in StorageProfile.allCases { #expect(rows(p, env).map(\.kind) == EngineRow.Kind.allCases, "\(p)") }
    }

    @Test func rowsOutsideThePackSaySoAndNeverCountAsMissing() throws {
        let home = try tmp("rows-outside"); defer { try? FileManager.default.removeItem(at: home) }
        let env = ["PUTARANFILE_HOME": home.path]
        let core = rows(.core, env), photo = rows(.photo, env), full = rows(.full, env)
        #expect(core.filter { $0.state == .outside }.map(\.kind) == [.python, .photoAI, .videoAI])
        #expect(photo.filter { $0.state == .outside }.map(\.kind) == [.videoAI])
        #expect(full.allSatisfy { $0.state != .outside })
        #expect(core[3].ok && core[4].ok && photo[4].ok, "not needed is not missing")
        #expect(core[3].detail(size: size) == "Di luar paket ini" && core[4].detail(size: size) == "Di luar paket ini")
    }

    @Test func installedAndMissingEnginesAreToldApartAndTheDownloadIsEstimated() throws {
        let home = try tmp("rows-states"); defer { try? FileManager.default.removeItem(at: home) }
        let env = ["PUTARANFILE_HOME": home.path]
        var r = rows(.full, env)
        guard case .missing(let photoBytes) = r[3].state, case .missing(let videoBytes) = r[4].state else { Issue.record("empty runtime: both AI rows are missing"); return }
        #expect(photoBytes > 0 && videoBytes > 0)
        #expect(r[3].detail(size: size) == "Belum terpasang · unduh ±\(size(photoBytes))")
        #expect(r[4].detail(size: size).hasPrefix("Belum terpasang · unduh tambahan ±"), "video is an addition to the photo AI")
        try fakeHome(home)
        r = rows(.full, env)
        #expect(r[3].state == .ready(inApp: false) && r[4].state == .ready(inApp: false))
        #expect(r[3].detail(size: size) == "Terpasang" && r[0].ok)
        // PyTorch gone: photo AI still fine, only the video row is missing
        try FileManager.default.removeItem(at: home.appendingPathComponent("smart-rembg/.venv/lib/python3.12/site-packages/torch"))
        r = rows(.full, env)
        #expect(r[3].ok && r[4].isMissing)
        // the same disk under a smaller pack: video is outside, so it is not missing
        #expect(rows(.photo, env)[4].state == .outside)
    }

    @Test func aMissingTerminalToolSaysHowToInstallIt() {
        let r = EngineRow(kind: .ffmpeg, state: .missing(bytes: 0), fix: "brew install ffmpeg")
        #expect(r.detail(size: size) == "Belum terpasang · pasang lewat Terminal:")
        #expect(EngineRow(kind: .python, state: .missing(bytes: 0), fix: nil).detail(size: size) == "Belum terpasang")
        #expect(EngineRow(kind: .converter, state: .ready(inApp: true), fix: nil).detail(size: size) == "Sudah termasuk di app")
    }
}

/// The words of the pack question and of the delete buttons.
@Suite struct DeleteCopyTests {
    private let size: (Int64) -> String = { String(format: "%.2f GB", Double($0) / 1e9) }
    private func plan(_ to: StorageProfile, video: Int64, photo: Int64) throws -> PackChange.Plan {
        guard case .ask(let s) = PackChange.start(current: .full, target: to, disk: PackChange.Disk(video: video, photo: photo)) else { throw CopyError.noQuestion }
        return s.plan
    }
    enum CopyError: Error { case noQuestion }

    @Test func theComponentsAreNamedByFunctionWithTheirRealSize() throws {
        let p = try plan(.core, video: 1_170_000_000, photo: 1_100_000_000)
        #expect(p.components.map(\.title) == ["AI Hapus Latar Video (MatAnyone · PyTorch)", "AI Hapus Latar Foto (BiRefNet)"])
        #expect(DeleteCopy.deleteTitle(p, size: size) == "Hapus ±2.27 GB file AI?")
    }

    @Test func theFinalQuestionSaysWhatGoesHowMuchAndWhatNeedsADownloadAgain() throws {
        let both = try plan(.core, video: 1_170_000_000, photo: 1_100_000_000), video = try plan(.photo, video: 1_170_000_000, photo: 0)
        #expect(both.featureName == "Hapus Latar Foto dan Video" && video.featureName == "Hapus Latar Video")
        let b = DeleteCopy.deleteBody(video, size: size)
        #expect(b.contains("tidak lewat Tempat Sampah") && b.contains("Hapus Latar Video") && b.contains("±1.17 GB") && b.contains("diunduh ulang") && b.contains("internet"))
        #expect(DeleteCopy.deleteBody(both, size: size).contains("Hapus Latar Foto dan Video"))
        #expect(DeleteCopy.confirmButton == "Ya, Hapus Permanen" && DeleteCopy.cancelButton == "Batal")
    }

    @Test func theFirstQuestionKeepsTheThreeAnswers() throws {
        let p = try plan(.photo, video: 1_170_000_000, photo: 0)
        #expect(DeleteCopy.moveTitle(p) == "Pindah ke “+ Remove BG Foto”?")
        #expect(DeleteCopy.keepButton == "Pindah Paket, Simpan File AI" && DeleteCopy.askDeleteButton == "Hapus File AI untuk Hemat Ruang…")
        #expect(DeleteCopy.keptNote(p, size: size) == "Pindah ke “+ Remove BG Foto”. File AI (±1.17 GB) tetap ada; bisa balik tanpa unduh ulang.")
        #expect(DeleteCopy.deletedNote(p, size: size) == "Pindah ke “+ Remove BG Foto”. File AI dihapus, ±1.17 GB dibebaskan.")
    }

    @Test func theStorageButtonsExplainTheImpactBeforeDeleting() {
        let v = DeleteCopy.aiVideo(bytes: 1_170_000_000, size: size), a = DeleteCopy.allAI(bytes: 2_270_000_000, size: size)
        #expect(v.title == "Hapus AI Video?" && v.message.contains("±1.17 GB") && v.message.contains("diunduh ulang") && v.message.contains("Hapus Latar Foto tetap jalan"))
        #expect(a.title == "Hapus semua file AI?" && a.message.contains("±2.27 GB") && a.message.contains("Konversi dan kompres tetap jalan"))
        #expect(v.button == "Hapus Permanen" && a.done == "Semua file AI dihapus.")
    }

    @Test func noRawJargonInTheSentences() throws {
        let p = try plan(.core, video: 1, photo: 1)
        let text = [DeleteCopy.moveBody, DeleteCopy.keepHint, DeleteCopy.deleteBody(p, size: size), DeleteCopy.aiVideo(bytes: 1, size: size).message, DeleteCopy.allAI(bytes: 1, size: size).message].joined(separator: " ").lowercased()
        for bad in ["modul", "library", "bobot", "runtime", "cache", "venv"] { #expect(!text.contains(bad), "\(bad)") }
    }
}
