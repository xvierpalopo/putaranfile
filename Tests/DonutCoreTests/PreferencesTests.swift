import Foundation
import Testing
@testable import DonutCore

/// v0.4.0: Control Center settings, gestures, silent launch, per-category Donut layout.
@Suite struct PreferencesTests {
    private func freshDefaults() -> UserDefaults {
        let name = "putaranfile-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: migration

    @Test func v030SettingsSurviveTheUpgradeAndGetTheNewDefaults() {
        let d = freshDefaults()
        // exactly the keys a v0.3.0 install wrote (AppSettings.save before M8)
        d.set("ketat", forKey: "edgeMode"); d.set("prores4444", forKey: "videoPreset"); d.set("/Users/x/Out", forKey: "outputFolder")
        d.set("kuat", forKey: "compressLevel"); d.set(["photo": ["jpg": 7]], forKey: "formatUsage"); d.set(true, forKey: "hasCompletedOnboarding")
        d.set("full", forKey: "storageProfile"); d.set("cpu", forKey: "deviceMode")

        let s = AppSettings.load(d)
        #expect(s.edge == .ketat && s.video == .prores4444 && s.compress == .kuat && s.profile == .full && s.device == .cpu)
        #expect(s.outputFolder?.path == "/Users/x/Out" && s.hasCompletedOnboarding && s.usage.count(.photo, "jpg") == 7)

        // new knobs: the old behaviour stays the default
        #expect(!s.launchAtLogin && s.openWindowOnManualLaunch && !s.showInDock && s.closeWindowToTray)
        #expect(s.dragTriggerEnabled && s.dragModifier == .option && s.flipKey == .tab && s.scrollToFlipEnabled)
        #expect(s.donutSize == .normal && s.glassClarity == .bening && s.accent == .ungu && s.appearance == .sistem && s.layout.isDefault)

        // saving the migrated settings must not lose either generation
        s.save(d)
        #expect(AppSettings.load(d) == s)
    }

    @Test func everyNewSettingRoundTripsAndGarbageFallsBackToTheDefault() {
        let d = freshDefaults()
        var s = AppSettings()
        s.launchAtLogin = true; s.openWindowOnManualLaunch = false; s.showInDock = true; s.closeWindowToTray = false
        s.dragTriggerEnabled = false; s.dragModifier = .controlOption; s.flipKey = .none; s.scrollToFlipEnabled = false
        s.donutSize = .besar; s.glassClarity = .seimbang; s.accent = .biru; s.appearance = .gelap
        s.layout.setHidden("convert-pdf", true, in: .foto)
        s.save(d)
        #expect(AppSettings.load(d) == s)

        d.set("nonsense", forKey: "dragModifier"); d.set(Data("not json".utf8), forKey: "donutLayout"); d.set("x", forKey: "donutSize")
        let g = AppSettings.load(d)
        #expect(g.dragModifier == .option && g.donutSize == .normal && g.layout.isDefault)  // a broken value never stops the app
    }

    // MARK: gestures

    @Test func dragModifierDefaultsToOptionAndCombinationsNeedBothKeys() {
        var s = AppSettings()
        #expect(s.triggers(with: [.option]) && !s.triggers(with: []) && !s.triggers(with: [.control]) && !s.triggers(with: [.command]))
        s.dragModifier = .controlOption
        #expect(!s.triggers(with: [.option]) && !s.triggers(with: [.control]) && s.triggers(with: [.control, .option]))
        s.dragModifier = .command
        #expect(s.triggers(with: [.command]) && !s.triggers(with: [.option]))
        s.dragModifier = .shift
        #expect(s.triggers(with: [.shift]) && !s.triggers(with: [.control]))
        s.dragModifier = .control; s.dragTriggerEnabled = false
        #expect(!s.triggers(with: [.control]))  // switched off: no modifier starts a Donut
    }

    @Test func flipKeyNoneNeverCapturesTabSoOptionTabKeepsSwitchingWindows() {
        var s = AppSettings()
        #expect(s.keyAction(code: 48) == .flip && s.keyAction(code: 53) == .cancel && s.keyAction(code: 49) == nil)  // Tab flips, Esc cancels
        s.flipKey = .space
        #expect(s.keyAction(code: 49) == .flip && s.keyAction(code: 48) == nil)
        s.flipKey = .e
        #expect(s.keyAction(code: 14) == .flip && s.keyAction(code: 48) == nil)
        s.flipKey = .none
        #expect(s.keyAction(code: 48) == nil && s.keyAction(code: 49) == nil && s.keyAction(code: 14) == nil)  // nothing but Esc
        #expect(s.keyAction(code: 53) == .cancel)
        #expect(FlipKey.none.keyCode == nil)
    }

    @Test func noneKeyMeansTheWheelIsTheOnlyWayEvenIfItWasSwitchedOff() {
        var s = AppSettings()
        s.flipKey = .none; s.scrollToFlipEnabled = false
        #expect(s.wheelFlips)  // otherwise Side B would be unreachable
        s.flipKey = .tab
        #expect(!s.wheelFlips)
        s.scrollToFlipEnabled = true
        #expect(s.wheelFlips)
    }

    @Test func theCaptionHintNamesTheRealWaysToFlip() {
        var s = AppSettings()
        #expect(s.flipWays == "Tab atau scroll")
        s.flipKey = .none
        #expect(s.flipWays == "Scroll")
        s.flipKey = .space; s.scrollToFlipEnabled = false
        #expect(s.flipWays == "Spasi")
        s.flipKey = .e; s.scrollToFlipEnabled = true
        #expect(s.flipWays == "E atau scroll")
    }

    // MARK: silent launch

    @Test func backgroundLaunchNeverOpensTheControlCenterButAManualOneDoes() {
        let s = AppSettings()
        let bg = LaunchMode.isBackground(arguments: ["PutaranFile", "--background"], loginItem: false)
        let manual = LaunchMode.isBackground(arguments: ["PutaranFile"], loginItem: false)
        #expect(bg && !manual)
        #expect(LaunchMode.isBackground(arguments: ["PutaranFile"], loginItem: true))  // started by the login item event
        #expect(!LaunchMode.opensControlCenter(background: bg, settings: s))
        #expect(LaunchMode.opensControlCenter(background: manual, settings: s))
        var quiet = s; quiet.openWindowOnManualLaunch = false
        #expect(!LaunchMode.opensControlCenter(background: manual, settings: quiet))
    }

    @Test func dockIconFollowsTheWindowOrTheChoiceAndClosingHidesOrQuits() {
        var s = AppSettings()
        #expect(!LaunchMode.showsInDock(windowOpen: false, settings: s))  // background: Menu Bar only
        #expect(LaunchMode.showsInDock(windowOpen: true, settings: s))
        s.showInDock = true
        #expect(LaunchMode.showsInDock(windowOpen: false, settings: s))
        #expect(LaunchMode.closeKeepsRunning(s))
        s.closeWindowToTray = false
        #expect(!LaunchMode.closeKeepsRunning(s))
    }

    // MARK: look

    @Test func donutSizeScalesAndEveryAccentHasADistinctColourPerAppearance() {
        #expect(DonutSize.kecil.scale < DonutSize.normal.scale && DonutSize.normal.scale == 1 && DonutSize.besar.scale > 1)
        #expect(Set(AccentChoice.allCases.map { $0.rgb(dark: false) }).count == AccentChoice.allCases.count)
        #expect(Set(AccentChoice.allCases.map { $0.rgb(dark: true) }).count == AccentChoice.allCases.count)
        #expect(AccentChoice.navy.rgb(dark: false) != AccentChoice.navy.rgb(dark: true))  // navy is unreadable on a dark window as it is
        #expect(AccentChoice.ungu.rgb(dark: false) == 0x7D39EE && AccentChoice.ungu.rgb(dark: true) == 0xAE84F4)  // the logo's purple, same as Windows
        #expect(AccentChoice.allCases.first == .ungu && AppSettings().accent == .ungu)
    }

    // MARK: Donut layout per category

    private let photoFiles = [URL(fileURLWithPath: "/tmp/putaranfile-preview/a.jpg")]

    private func ids(_ side: Side, _ s: AppSettings, files: [URL]? = nil) -> [String] {
        SlicePlanner.slices(side: side, files: files ?? photoFiles, settings: s).map(\.id)
    }

    @Test func noOverrideLeavesTheDonutExactlyAsBefore() {
        let s = AppSettings()
        #expect(ids(.a, s) == SlicePlanner.rawSlices(side: .a, files: photoFiles, settings: s).map(\.id))
        #expect(ids(.a, s) == ["bg-photo", "compress", "convert-png", "convert-webp", "convert-pdf"])
    }

    @Test func reorderingAndHidingApplyPerCategoryAndOnlyThere() {
        var s = AppSettings()
        s.layout.setOrder(["convert-webp", "convert-png", "bg-photo"], in: .foto)
        s.layout.setHidden("compress", true, in: .foto)
        #expect(ids(.a, s) == ["convert-webp", "convert-png", "bg-photo", "convert-pdf"])  // listed first in that order, the rest keep their place, hidden is gone

        let video = [URL(fileURLWithPath: "/tmp/putaranfile-preview/a.mp4")]
        var full = s; full.profile = .full  // video Remove BG needs the biggest pack
        #expect(ids(.a, full, files: video) == ["bg-video", "compress", "convert-gif", "convert-mp3", "convert-mov"])  // Video is untouched
        #expect(ids(.b, s).contains("convert-avif"))
    }

    @Test func aFaceCanNeverBeHiddenEmpty() {
        var s = AppSettings()
        for id in ["bg-photo", "compress", "convert-png", "convert-webp", "convert-pdf"] { s.layout.setHidden(id, true, in: .foto) }
        #expect(!ids(.a, s).isEmpty)  // everything hidden = back to the full face rather than a Donut that never shows
    }

    @Test func resetCategoryAndResetAllReturnToTheDefault() {
        var s = AppSettings()
        s.layout.setHidden("convert-pdf", true, in: .foto); s.layout.setHidden("convert-gif", true, in: .video)
        #expect(s.layout.isCustomized(.foto) && s.layout.isCustomized(.video) && !s.layout.isDefault)
        s.layout.reset(.foto)
        #expect(!s.layout.isCustomized(.foto) && s.layout.isCustomized(.video))
        #expect(ids(.a, s).contains("convert-pdf"))
        s.layout.resetAll()
        #expect(s.layout.isDefault && s.layout == DonutLayout())
    }

    @Test func theEditorSeesEveryTargetEvenTheOnesTheSampleFileWouldHide() {
        let s = AppSettings()
        let all = DonutCategory.foto.editorSlices(side: .a, settings: s) + DonutCategory.foto.editorSlices(side: .b, settings: s)
        let names = all.map(\.id)
        #expect(names.contains("convert-png") && names.contains("convert-jpg") && names.contains("convert-heic") && names.contains("bg-photo") && names.contains("compress"))
        #expect(Set(names).count == names.count)
        #expect(DonutCategory.pdf.editorSlices(side: .a, settings: s).map(\.id).contains("merge"))  // only appears for two PDFs, still editable
    }

    @Test func theEditorKeepsHiddenRowsInTheListInTheUsersOrder() {
        var s = AppSettings()
        s.layout.setOrder(["convert-pdf", "compress"], in: .foto)
        s.layout.setHidden("compress", true, in: .foto)
        let rows = s.layout.ordered(DonutCategory.foto.editorSlices(side: .a, settings: s), in: .foto).map(\.id)
        #expect(rows.prefix(2) == ["convert-pdf", "compress"] && rows.contains("bg-photo"))  // hidden "compress" is still a row, switched off
    }

    @Test func layoutKeepsWorkingWhenAdaptiveRankingMovesAFormatToAnotherSide() {
        var s = AppSettings()
        s.layout.setHidden("convert-avif", true, in: .foto)  // lives on Side B by default
        for _ in 0..<5 { s.usage.record(.photo, "avif") }       // now it is a favourite and climbs onto Side A
        #expect(!ids(.a, s).contains("convert-avif") && !ids(.b, s).contains("convert-avif"))
    }

    @Test func eachFileClassBelongsToExactlyOneCategory() {
        for c in FileClass.allCases { #expect(DonutCategory.allCases.filter { $0.classes.contains(c) }.count == 1) }
        #expect(DonutCategory.of(.spreadsheet) == .dokumen && DonutCategory.of(.archive) == .arsip)
        #expect(Set(DonutCategory.allCases.map(\.title)) == ["Foto", "Video", "PDF", "Dokumen", "Audio", "Arsip"])
    }
}
