import Foundation
import Testing
@testable import DonutCore

/// v0.4.0 gestures: mouse button, Hold-to-Open, drag distance, the global shortcut, the starting side, and what an older install keeps.
@Suite struct GestureTests {
    private func freshDefaults() -> UserDefaults {
        let name = "putaranfile-gesture-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: defaults and ranges

    @Test func newGestureSettingsDefaultToTheOldBehaviour() {
        let s = AppSettings()
        #expect(s.dragModifier == .option && s.dragButton == .left && !s.holdToOpenEnabled && s.holdToOpenMs == 450 && s.dragDistance == 12)
        #expect(!s.globalShortcutEnabled && s.globalShortcut == .default && s.globalShortcut.text == "Ctrl+Shift+Space" && s.startSide == .a)
        #expect(DragModifier.allCases == [.option, .control, .shift, .command, .controlOption, .none])
        #expect(DragButton.allCases == [.left, .middle, .right])
    }

    @Test func sliderValuesAreClampedToTheirRanges() {
        var s = AppSettings()
        s.holdToOpenMs = 5; s.dragDistance = 900
        #expect(s.holdToOpenMs == 250 && s.dragDistance == 40)
        s.holdToOpenMs = 99_999; s.dragDistance = -3
        #expect(s.holdToOpenMs == 1000 && s.dragDistance == 8)
        s.holdToOpenMs = 700; s.dragDistance = 20
        #expect(s.holdToOpenMs == 700 && s.dragDistance == 20)
    }

    // MARK: Drag Distance

    @Test func dragDistanceIsEuclideanAndFollowsTheSetting() {
        var s = AppSettings()
        #expect(!s.dragDistanceReached(dx: 8, dy: 8) && s.dragDistanceReached(dx: 9, dy: 8) && s.dragDistanceReached(dx: 0, dy: -12) && !s.dragDistanceReached(dx: 0, dy: 11))
        s.dragDistance = 40
        #expect(!s.dragDistanceReached(dx: 20, dy: 20) && s.dragDistanceReached(dx: 29, dy: 29))
        s.dragDistance = 8
        #expect(s.dragDistanceReached(dx: -8, dy: 0))
    }

    @Test func aPressThatMovesLessThanTheDistanceNeverOpensAndNeverAsksThePasteboard() {
        var s = AppSettings()
        var asked = 0
        var session = DragSession(x: 100, y: 100)
        let r = session.move(x: 105, y: 108, at: 0, held: [.option], settings: s) { asked += 1; return true }  // 9.4 < 12
        #expect(r == .none && !session.reached && asked == 0)
        let r2 = session.move(x: 112, y: 100, at: 0.05, held: [.option], settings: s) { asked += 1; return true }  // exactly 12
        #expect(r2 == .open && asked == 1)
        s.dragDistance = 30
        var far = DragSession(x: 0, y: 0)
        #expect(far.move(x: 20, y: 0, at: 0, held: [.option], settings: s, isFileDrag: { true }) == .none)
        #expect(far.move(x: 30, y: 0, at: 0.1, held: [.option], settings: s, isFileDrag: { true }) == .open)
    }

    @Test func aDragNothingCanOpenNeverTouchesThePasteboard() {
        var asked = 0
        var s = AppSettings(); s.dragTriggerEnabled = false
        var session = DragSession(x: 0, y: 0)
        #expect(session.move(x: 200, y: 0, at: 0, held: [.option], settings: s) { asked += 1; return true } == .none && asked == 0)
        s.dragTriggerEnabled = true
        var plain = DragSession(x: 0, y: 0)  // modifier not held, Hold-to-Open off
        #expect(plain.move(x: 200, y: 0, at: 0, held: [], settings: s) { asked += 1; return true } == .none && asked == 0)
    }

    @Test func aDragThatIsNotAFileDragNeverOpens() {
        let s = AppSettings()
        var marquee = DragSession(x: 0, y: 0)  // a selection rectangle in Finder: the drag pasteboard did not change
        #expect(marquee.move(x: 80, y: 80, at: 0, held: [.option], settings: s, isFileDrag: { false }) == .none && !marquee.reached)
        #expect(marquee.move(x: 90, y: 90, at: 0.1, held: [.option], settings: s, isFileDrag: { true }) == .open)  // it opens the moment a file drag really starts
    }

    @Test func theModifierMayBePressedAfterTheDragHasStarted() {
        let s = AppSettings()
        var session = DragSession(x: 0, y: 0)
        #expect(session.move(x: 50, y: 0, at: 0, held: [], settings: s, isFileDrag: { true }) == .none)
        #expect(session.move(x: 60, y: 0, at: 0.2, held: [.option], settings: s, isFileDrag: { true }) == .open)
        #expect(session.move(x: 70, y: 0, at: 0.3, held: [.option], settings: s, isFileDrag: { true }) == .none)  // opened once per press
    }

    // MARK: modifiers and buttons

    @Test func everyModifierChoiceNeedsExactlyItsKeys() {
        var s = AppSettings()
        for (m, held, notHeld) in [(DragModifier.option, ModifierKeys.option, ModifierKeys.control), (.control, .control, .shift), (.shift, .shift, .command), (.command, .command, .option)] {
            s.dragModifier = m
            #expect(s.triggers(with: held) && !s.triggers(with: notHeld) && !s.triggers(with: []), "\(m)")
        }
        s.dragModifier = .controlOption
        #expect(!s.triggers(with: .option) && !s.triggers(with: .control) && s.triggers(with: [.control, .option]) && s.triggers(with: [.control, .option, .shift]))
    }

    @Test func noModifierOnTheLeftButtonNeverOpensTheDonutByItself() {
        var s = AppSettings(); s.dragModifier = .none
        #expect(!s.modifierWorks && !s.triggers(with: []) && !s.triggers(with: .shift))  // it would be every file drag
        s.holdToOpenEnabled = true
        #expect(s.holdOpens)  // only Hold-to-Open
        s.dragButton = .middle
        #expect(s.modifierWorks && s.triggers(with: []))  // a middle-button drag is already a deliberate gesture
        s.dragButton = .right
        #expect(s.triggers(with: []))
        s.dragModifier = .shift; s.dragButton = .left
        #expect(s.triggers(with: .shift) && !s.triggers(with: []))
        s.dragTriggerEnabled = false
        #expect(!s.triggers(with: .shift) && !s.holdOpens)  // the master switch turns both drag modes off
    }

    // MARK: Hold-to-Open

    @Test func holdToOpenWaitsForTheConfiguredPause() {
        var s = AppSettings(); s.holdToOpenEnabled = true
        #expect(!s.holdElapsed(stillMs: 449) && s.holdElapsed(stillMs: 450))
        s.holdToOpenMs = 250
        #expect(s.holdElapsed(stillMs: 250) && !s.holdElapsed(stillMs: 249))
        s.holdToOpenMs = 1000
        #expect(!s.holdElapsed(stillMs: 999) && s.holdElapsed(stillMs: 1000))
    }

    @Test func holdOpensOnlyAfterTheDistanceAndOnlyWhenThePointerStaysStill() {
        var s = AppSettings(); s.holdToOpenEnabled = true; s.dragModifier = .option
        var session = DragSession(x: 0, y: 0)
        // the drag starts without the modifier: nothing opens, the pause clock starts at the first sample past the distance
        #expect(session.move(x: 40, y: 0, at: 1.0, held: [], settings: s, isFileDrag: { true }) == .none && session.reached)
        #expect(session.holdDeadline(settings: s) == 1.45)
        #expect(session.tick(x: 40, y: 0, at: 1.44, settings: s) == .none)             // 440 ms
        #expect(session.tick(x: 40, y: 0, at: 1.45, settings: s) == .open)             // 450 ms
        #expect(session.opened && session.holdDeadline(settings: s) == nil)
        #expect(session.tick(x: 40, y: 0, at: 2.0, settings: s) == .none)              // once
    }

    @Test func movingBeyondTheToleranceRestartsThePause() {
        var s = AppSettings(); s.holdToOpenEnabled = true; s.holdToOpenMs = 500
        var session = DragSession(x: 0, y: 0)
        _ = session.move(x: 30, y: 0, at: 0, held: [], settings: s, isFileDrag: { true })
        #expect(session.tick(x: 30 + 6, y: 0, at: 0.4, settings: s) == .none && session.holdDeadline(settings: s) == 0.5)  // 6 pt wobble is still still
        #expect(session.tick(x: 30 + 7, y: 0, at: 0.45, settings: s) == .none)           // 7 pt: the pointer moved, the pause starts again here
        #expect(session.holdDeadline(settings: s) == 0.95)
        #expect(session.tick(x: 37, y: 0, at: 0.94, settings: s) == .none)
        #expect(session.tick(x: 37, y: 0, at: 0.95, settings: s) == .open)
        var drifting = DragSession(x: 0, y: 0)
        _ = drifting.move(x: 30, y: 0, at: 0, held: [], settings: s, isFileDrag: { true })
        #expect(drifting.move(x: 45, y: 0, at: 0.3, held: [], settings: s, isFileDrag: { true }) == .none)  // a drag event beyond the tolerance re-anchors too
        #expect(drifting.holdDeadline(settings: s) == 0.8)
    }

    @Test func holdToOpenIsOffByDefaultAndFollowsTheMasterSwitch() {
        var s = AppSettings()
        var session = DragSession(x: 0, y: 0)
        _ = session.move(x: 50, y: 0, at: 0, held: [], settings: s, isFileDrag: { true })
        #expect(session.holdDeadline(settings: s) == nil && session.tick(x: 50, y: 0, at: 10, settings: s) == .none)
        s.holdToOpenEnabled = true; s.dragTriggerEnabled = false
        #expect(!s.holdOpens && session.tick(x: 50, y: 0, at: 10, settings: s) == .none)
    }

    @Test func holdWithNoModifierOnTheLeftButtonIsTheOnlyWayToOpen() {
        var s = AppSettings(); s.dragModifier = .none; s.holdToOpenEnabled = true
        var session = DragSession(x: 0, y: 0)
        #expect(session.move(x: 60, y: 0, at: 0, held: [.option, .shift], settings: s, isFileDrag: { true }) == .none)  // keys do not open it
        #expect(session.tick(x: 60, y: 0, at: 0.45, settings: s) == .open)
    }

    // MARK: global shortcut

    @Test func shortcutsParseAndFormatBack() {
        let cases: [(String, ModifierKeys, UInt16)] = [("Ctrl+Option+Space", [.control, .option], 49), ("shift + control + k", [.control, .shift], 40), ("Option+F9", [.option], 101),
                                                       ("Control+Shift+5", [.control, .shift], 23), ("Cmd+Shift+/", [.command, .shift], 44), ("alt+Left", [.option], 123)]
        for (text, mods, code) in cases {
            let sc = Shortcut.parse(text)
            #expect(sc?.mods == mods && sc?.keyCode == code, "\(text)")
            #expect(Shortcut.parse(sc?.text) == sc, "\(text)")
        }
    }

    @Test(arguments: ["", "Space", "Ctrl", "Ctrl+", "Ctrl+Esc", "Win+K", "Ctrl+Option+Nope", "K+Ctrl", "Shift+K", "Shift+Space", "+++"])
    func shortcutsNeedAModifierAndABindableKey(text: String) { #expect(Shortcut.parse(text) == nil) }

    @Test func aRecordedKeyIsAcceptedOnlyWithAUsableModifierAndKey() {
        #expect(Shortcut.from(mods: [], keyCode: 40) == nil)                       // no modifier
        #expect(Shortcut.from(mods: [.control], keyCode: 53) == nil)               // Esc cancels the recorder, it is never a shortcut
        #expect(Shortcut.from(mods: [.control], keyCode: 59) == nil)               // a modifier key itself
        #expect(Shortcut.from(mods: [.shift], keyCode: 40) == nil)                 // Shift+K would swallow capital K everywhere
        #expect(Shortcut.from(mods: [.shift], keyCode: 96) != nil)                 // Shift+F5 types nothing
        #expect(Shortcut.from(mods: [.control], keyCode: 40)?.text == "Ctrl+K")
        #expect(Shortcut.rejection(mods: [], keyCode: 40) != nil && Shortcut.rejection(mods: [.shift], keyCode: 49) != nil && Shortcut.rejection(mods: [.control], keyCode: 40) == nil)
    }

    @Test func theDefaultShortcutIsCtrlShiftSpaceAndRegistersWithCarbonModifiers() {
        let d = Shortcut.default
        #expect(d.text == "Ctrl+Shift+Space" && d.symbols == "⌃⇧Space" && d.parts == ["⌃", "⇧", "Space"] && d.keyCode == 49)
        #expect(d.carbonModifiers == 0x1000 | 0x200)  // controlKey | shiftKey
        #expect(Shortcut(mods: [.command, .option], keyCode: 40).carbonModifiers == 0x100 | 0x800)
        #expect(d.knownConflict == nil)
    }

    @Test func knownSystemCombinationsAreWarnedAbout() {
        #expect(Shortcut.parse("Cmd+Space")?.knownConflict?.contains("Spotlight") == true)
        #expect(Shortcut.parse("Ctrl+Space")?.knownConflict?.contains("sumber input") == true)
        #expect(Shortcut.parse("Cmd+Shift+4")?.knownConflict?.contains("Tangkapan layar") == true)
        #expect(Shortcut.parse("Cmd+K")?.knownConflict != nil)                     // ⌘ + a letter is somebody's menu item
        #expect(Shortcut.parse("Ctrl+Option+K")?.knownConflict == nil)
    }

    @Test func everyKeyNameIsUniqueAndKeyCodesMatchAppKit() {
        let codes = (0...127).compactMap { c in Shortcut.keyName(UInt16(c)).map { (c, $0) } }
        #expect(Set(codes.map(\.1)).count == codes.count)
        #expect(Shortcut.keyName(49) == "Space" && Shortcut.keyName(0) == "A" && Shortcut.keyName(122) == "F1" && Shortcut.keyName(126) == "Up")
        #expect(Shortcut.keyName(53) == nil && Shortcut.keyName(55) == nil)         // Esc and Command
    }

    @Test func openWaysListEveryWayTheDonutCanOpen() {
        var s = AppSettings()
        #expect(s.openWays == ["⌥ Option + seret"])
        s.holdToOpenEnabled = true; s.globalShortcutEnabled = true; s.dragButton = .middle
        #expect(s.openWays == ["⌥ Option + seret klik tengah", "seret lalu tahan 450 ms", "⌃⇧Space"])
        s.dragModifier = .none; s.dragButton = .left
        #expect(s.openWays == ["seret lalu tahan 450 ms", "⌃⇧Space"])
        s.dragTriggerEnabled = false
        #expect(s.openWays == ["⌃⇧Space"])
        s.globalShortcutEnabled = false
        #expect(s.openWays.isEmpty)
    }

    // MARK: migration

    @Test func gestureSettingsSurviveASaveAndLoad() {
        let d = freshDefaults()
        var s = AppSettings()
        s.dragModifier = .none; s.dragButton = .right; s.holdToOpenEnabled = true; s.holdToOpenMs = 700; s.dragDistance = 20
        s.globalShortcutEnabled = true; s.globalShortcut = Shortcut.parse("Ctrl+Option+K")!; s.startSide = .b; s.flipKey = .none; s.accent = .navy
        s.save(d)
        let b = AppSettings.load(d)
        #expect(b == s)
        #expect(d.string(forKey: "dragButton") == "right" && d.string(forKey: "globalShortcut") == "Ctrl+Option+K" && d.string(forKey: "startSide") == "b" && d.integer(forKey: "settingsSchema") == AppSettings.schema)
    }

    @Test func aV030InstallKeepsEverythingAndGetsTheNewDefaults() {
        let d = freshDefaults()
        d.set("ketat", forKey: "edgeMode"); d.set("kuat", forKey: "compressLevel"); d.set(true, forKey: "hasCompletedOnboarding"); d.set("shift", forKey: "dragModifier") // dragModifier arrived in dev builds
        let s = AppSettings.load(d)
        #expect(s.edge == .ketat && s.compress == .kuat && s.hasCompletedOnboarding && s.dragModifier == .shift)
        #expect(s.dragButton == .left && !s.holdToOpenEnabled && s.holdToOpenMs == 450 && s.dragDistance == 12 && !s.globalShortcutEnabled && s.globalShortcut == .default && s.startSide == .a)
        #expect(s.accent == .ungu)
    }

    @Test func theNavyAFirstV040BuildWroteAsTheDefaultMovesToPurpleButOtherChoicesStay() {
        let d = freshDefaults()
        d.set("navy", forKey: "accentColor")  // no settingsSchema: written by a build that saved every key
        #expect(AppSettings.load(d).accent == .ungu)
        d.set("hijau", forKey: "accentColor")
        #expect(AppSettings.load(d).accent == .hijau)
        d.set("mono", forKey: "accentColor")
        #expect(AppSettings.load(d).accent == .mono)
    }

    @Test func aNavyChosenAfterTheMigrationIsKept() {
        let d = freshDefaults()
        var s = AppSettings.load(d); s.accent = .navy; s.save(d)  // saved with the schema: this is a choice
        #expect(AppSettings.load(d).accent == .navy)
    }

    @Test func outOfRangeAndGarbageGestureValuesAreClampedOrDefaultedWithoutResettingTheRest() {
        let d = freshDefaults()
        d.set("alt-gr", forKey: "dragModifier"); d.set(5, forKey: "holdToOpenMs"); d.set(900, forKey: "dragDistance"); d.set("thumb", forKey: "dragButton")
        d.set("Space", forKey: "globalShortcut"); d.set("c", forKey: "startSide"); d.set("kuat", forKey: "compressLevel"); d.set("12", forKey: "dragDistance")
        let s = AppSettings.load(d)
        #expect(s.dragModifier == .option && s.dragButton == .left && s.globalShortcut == .default && s.startSide == .a)  // unknown values: the defaults
        #expect(s.holdToOpenMs == 250 && s.dragDistance == 12)                           // 5 -> 250; "12" is a string, not a number: the default
        #expect(s.compress == .kuat)                                                      // the neighbours are untouched
        d.set(900, forKey: "dragDistance"); d.set(99_999, forKey: "holdToOpenMs")
        let t = AppSettings.load(d)
        #expect(t.dragDistance == 40 && t.holdToOpenMs == 1000)
    }

    // MARK: starting side

    @Test func theDonutCanOpenOnSideBAlreadyTurned() {
        var st = DonutState()
        st.show(media: .photo, fileCount: 1, side: .b)
        #expect(st.side == .b && st.flipValue == 1 && st.flip.isSettled)
        st.show(media: .photo, fileCount: 1)
        #expect(st.side == .a && st.flipValue == 0)
        st.show(media: nil, fileCount: 2, side: .b); st.flipSide()
        #expect(st.side == .a && st.flip.target == 0)  // and a flip from there goes back to A
    }

    @Test func sideTitlesAndKeys() {
        #expect(Side.a.title == "Sisi A" && Side.b.title == "Sisi B" && Side(key: "b") == .b && Side(key: "x") == nil && Side.a.key == "a")
    }
}
