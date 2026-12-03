import Foundation
import Testing
@testable import DonutCore

private func defaults() -> UserDefaults {
    let d = UserDefaults(suiteName: "pf-onboarding-\(UUID().uuidString)")!
    return d
}

@Suite struct OnboardingSettingsTests {
    @Test func firstRunIsNotOnboardedAndHasSmartDefaults() {
        let s = AppSettings.load(defaults())
        #expect(!s.hasCompletedOnboarding && s.profile == .photo && s.device == .auto && s.compress == .seimbang && s.edge == .standar)
        #expect(s.video == .hevcAlpha && s.outputFolder == nil)
    }

    @Test func choicesSurviveARelaunchAndTheFlagStaysOn() {
        let d = defaults()
        AppSettings(compress: .kuat, hasCompletedOnboarding: true, profile: .core, device: .cpu).save(d)
        let back = AppSettings.load(d)
        #expect(back.hasCompletedOnboarding && back.profile == .core && back.device == .cpu && back.compress == .kuat)
    }

    @Test func aMacSetUpBeforeProfilesExistedStartsOnItsRealProfile() {
        #expect(AppSettings.load(defaults(), installed: .full).profile == .full)
        let d = defaults(); AppSettings(profile: .core).save(d)  // an explicit choice always wins over what is on disk
        #expect(AppSettings.load(d, installed: .full).profile == .core)
    }

    @Test func theDonutAndThePickerOnlyKnowPresetsMacCanMake() {
        #expect(VideoPreset.offered == [.hevcAlpha, .prores4444, .mp4Green])
        #expect(VideoPreset.webmAlpha.rawValue == "webm-alpha" && VideoPreset.webmAlpha.fileExtension == "webm")
        let p = OutputNaming.plan(input: URL(fileURLWithPath: "/x/v.mov"), media: .video, preset: .webmAlpha) { _ in false }
        #expect(p.files.map(\.lastPathComponent) == ["v_removebg_webm_alpha.webm"])
    }

    @Test func deviceOverrideReachesSmartRembgOnlyWhenNotAuto() {
        func args(_ d: DeviceMode, _ m: Media) -> [String] {
            let j = Job(input: URL(fileURLWithPath: "/x/a." + (m == .photo ? "jpg" : "mov")), action: .removeBG(m), device: d)
            return Sidecar.arguments(for: j, plan: OutputNaming.plan(for: j))
        }
        #expect(!args(.auto, .photo).contains("--device") && !args(.auto, .video).contains("--device"))
        #expect(args(.cpu, .photo).suffix(2) == ["--device", "cpu"] && args(.cpu, .video).suffix(2) == ["--device", "cpu"])
    }
}

@Suite struct ProfileStatusTests {
    @Test func coreNeedsOnlyFileeAndFfmpegPhotoAddsPythonAndBiRefNetFullAddsVideo() throws {
        let home = try tmp("profiles"); defer { try? FileManager.default.removeItem(at: home) }
        try fakeHome(home)
        let env = ["PUTARANFILE_HOME": home.path]
        #expect(Setup.status(env: env, profile: .core).items.map(\.part) == [.filee, .ffmpeg])
        #expect(Setup.status(env: env, profile: .photo).items.map(\.part) == EnginePart.allCases)
        #expect(Setup.status(env: env, profile: .core).ok(.filee) && !Setup.status(env: env, profile: .core).canPrepare)
        #expect(Setup.installedProfile(env: env) == .full)

        // take MatAnyone and torch away: the photo profile is still complete, full is not
        let rembg = home.appendingPathComponent("smart-rembg")
        try FileManager.default.removeItem(at: rembg.appendingPathComponent("vendor"))
        try FileManager.default.removeItem(at: rembg.appendingPathComponent(".venv/lib/python3.12/site-packages/torch"))
        try FileManager.default.removeItem(at: rembg.appendingPathComponent("models/matanyone"))
        #expect(Setup.status(env: env, profile: .photo).ok(.engine) && Setup.status(env: env, profile: .photo).ok(.models))
        #expect(!Setup.status(env: env, profile: .full).ok(.engine) && !Setup.status(env: env, profile: .full).ok(.models))
        #expect(Setup.installedProfile(env: env) == .photo)
    }

    @Test func profileSizesGrowAndModelListsMatchTheCli() {
        #expect(StorageProfile.core.estimateBytes < StorageProfile.photo.estimateBytes && StorageProfile.photo.estimateBytes < StorageProfile.full.estimateBytes)
        #expect(Setup.models(for: .core).isEmpty && Setup.models(for: .photo).map(\.path) == ["BiRefNet-general.onnx"])
        #expect(Setup.models(for: .full).count == 3 && Setup.modelBytes(.full) == Setup.modelBytes)
        #expect(StorageProfile.allCases.map(\.rawValue) == ["core", "photo", "full"])  // = `smart-rembg setup --profile` choices
    }
}

@Suite struct StorageManagerTests {
    @Test func countsEachPartAndRemovesVideoWithoutTouchingPhoto() throws {
        let home = try tmp("storage"); defer { try? FileManager.default.removeItem(at: home) }
        try fakeHome(home)
        let rembg = home.appendingPathComponent("smart-rembg"), site = rembg.appendingPathComponent(".venv/lib/python3.12/site-packages")
        for (n, bytes) in [("torch", 5000), ("torch-2.7.1.dist-info", 10), ("numpy", 3000), ("sympy", 700), ("onnxruntime-1.32.0.dist-info", 5)] {
            let d = site.appendingPathComponent(n); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try Data(count: bytes).write(to: d.appendingPathComponent("f"))
        }
        try Data(count: 400).write(to: rembg.appendingPathComponent("vendor/MatAnyone/matanyone/m.py"))
        let env = ["PUTARANFILE_HOME": home.path]
        let u = Storage.usage(env: env)
        #expect(u.photoModel == 972_666_916 && u.video >= 141_199_924 + 5000 + 700 + 400)
        #expect(u.total == u.filee + u.photoModel + u.engine + u.video && u.engine >= 3000)

        try Storage.removeVideo(env: env)
        #expect(!FileManager.default.fileExists(atPath: site.appendingPathComponent("torch").path))
        #expect(!FileManager.default.fileExists(atPath: rembg.appendingPathComponent("vendor/MatAnyone").path))
        #expect(!FileManager.default.fileExists(atPath: rembg.appendingPathComponent("models/matanyone").path))
        #expect(FileManager.default.fileExists(atPath: site.appendingPathComponent("numpy").path))  // photo survives
        #expect(Setup.status(env: env, profile: .photo).ok(.engine) && Setup.status(env: env, profile: .photo).ok(.models))

        try Storage.removeAI(env: env)
        #expect(!FileManager.default.fileExists(atPath: rembg.appendingPathComponent(".venv").path))
        #expect(FileManager.default.isExecutableFile(atPath: rembg.appendingPathComponent("smart-rembg").path))  // scripts and filee stay
        #expect(Setup.status(env: env, profile: .core).ok(.filee))
    }

    @Test func neverDeletesThroughALinkedCheckout() throws {
        let dir = try tmp("linked"); defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let dev = dir.appendingPathComponent("dev/smart-rembg"); try fm.createDirectory(at: dev.appendingPathComponent(".venv"), withIntermediateDirectories: true)
        try Data(count: 10).write(to: dev.appendingPathComponent(".venv/keep"))
        let home = dir.appendingPathComponent("home"); try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent("smart-rembg"), withDestinationURL: dev)
        #expect(throws: SetupError.self) { try Storage.removeAI(env: ["PUTARANFILE_HOME": home.path]) }
        #expect(throws: SetupError.self) { try Storage.removeVideo(env: ["PUTARANFILE_HOME": home.path]) }
        #expect(fm.fileExists(atPath: dev.appendingPathComponent(".venv/keep").path))
    }

    @Test func refusesAPathOutsideTheRuntimeHome() throws {
        let dir = try tmp("outside"); defer { try? FileManager.default.removeItem(at: dir) }
        let victim = dir.appendingPathComponent("victim"); try Data(count: 1).write(to: victim)
        let home = dir.appendingPathComponent("home"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        #expect(throws: SetupError.self) { try Storage.guardedRemove([victim], home: home) }
        #expect(FileManager.default.fileExists(atPath: victim.path))
    }
}
