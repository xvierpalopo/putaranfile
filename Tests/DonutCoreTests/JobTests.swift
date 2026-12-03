import Foundation
import Testing
@testable import DonutCore

private func url(_ s: String) -> URL { URL(fileURLWithPath: s) }
private func job(_ m: Media) -> Job { Job(input: url("/x/a." + (m == .photo ? "jpg" : "mov")), action: .removeBG(m), preset: .hevcAlpha) }

@Suite struct JobHelperTests {
    @Test func outputNamingNeverOverwrites() {
        let taken: Set<String> = ["/x/a_removebg.png", "/x/a_removebg 2.png", "/x/v_removebg_hevc_alpha.mov"]
        let p = OutputNaming.plan(input: url("/x/a.jpg"), media: .photo, preset: .hevcAlpha) { taken.contains($0.path) }
        #expect(p.argument.path == "/x/a_removebg 3.png" && p.files == [p.argument])
        let v = OutputNaming.plan(input: url("/x/v.mov"), media: .video, preset: .hevcAlpha) { taken.contains($0.path) }
        #expect(v.argument.path == "/x/v_removebg 2" && v.files.map(\.path) == ["/x/v_removebg 2_hevc_alpha.mov"])
        let free = OutputNaming.plan(input: url("/x/v.mov"), media: .video, preset: .prores4444) { _ in false }
        #expect(free.files.map(\.path) == ["/x/v_removebg_prores4444.mov"])
    }

    @Test func outputNamingHonoursFolderAndPreset() {
        let g = OutputNaming.plan(input: url("/x/v.mov"), media: .video, preset: .mp4Green, outputDir: url("/out")) { _ in false }
        #expect(g.files.map(\.path) == ["/out/v_removebg_greenscreen.mp4"] && g.argument.path == "/out/v_removebg")
        let c = OutputNaming.plan(for: Job(input: url("/x/a.png"), action: .convert("webp"), outputDir: url("/out")))
        #expect(c.argument.deletingLastPathComponent().path == "/out" && c.argument.lastPathComponent.hasPrefix(".putaranfile-"))
    }

    @Test func sidecarArgumentsMatchTheCliContract() {
        func args(_ j: Job) -> [String] { Sidecar.arguments(for: j, plan: OutputNaming.plan(for: j)) }
        #expect(args(Job(input: url("/x/v.mov"), action: .removeBG(.video), preset: .prores4444, edge: .ketat))
                == ["video", "/x/v.mov", "-o", "/x/v_removebg", "--format", "prores4444", "--edge-mode", "ketat"])
        #expect(args(Job(input: url("/x/v.mov"), action: .removeBG(.video), preset: .mp4Green))
                == ["video", "/x/v.mov", "-o", "/x/v_removebg", "--format", "mp4-greenscreen", "--edge-mode", "standar"])
        #expect(args(Job(input: url("/x/a.jpg"), action: .removeBG(.photo), preset: .hevcAlpha, edge: .halus))
                == ["photo", "/x/a.jpg", "-o", "/x/a_removebg.png", "--edge-mode", "halus"])
        let conv = Job(input: url("/x/a.png"), action: .convert("webp"))
        #expect(args(conv) == ["convert", "/x/a.png", "--to", "webp", "-o", OutputNaming.plan(for: conv).argument.path, "--json"])
    }

    @Test func settingsRoundTripAndDefaults() {
        let d = UserDefaults(suiteName: "pf-test-\(UUID().uuidString)")!
        #expect(AppSettings.load(d) == AppSettings())
        AppSettings(edge: .ketat, video: .mp4Green, outputFolder: url("/out")).save(d)
        let back = AppSettings.load(d)
        #expect(back.edge == .ketat && back.video == .mp4Green && back.outputFolder?.path == "/out")
        AppSettings(edge: .halus, video: .prores4444, outputFolder: nil).save(d)
        #expect(AppSettings.load(d).outputFolder == nil)
    }

    @Test func fileeJsonDecidesTheOutcomeNotTheExitCode() {
        let ok = #"log noise {"target":"webp","converted":1,"files":[{"source":"/x/a.png","state":"done","outputs":["/x/a.webp"]}]}"#
        #expect(Filee.event(stdout: ok) == .done(outputs: ["/x/a.webp"], elapsedS: 0))
        let bad = #"{"converted":0,"failed":1,"files":[{"source":"/x/a.png","state":"failed","outputs":[],"error":"no decoder"}]}"#
        #expect(Filee.event(stdout: bad) == .error(code: "E_CONVERT", message: "no decoder"))
        let skipped = #"{"files":[{"source":"/x/a.png","state":"skipped"}]}"#
        #expect(Filee.event(stdout: skipped) == .error(code: "E_CONVERT", message: "Hasil: skipped"))
        #expect(Filee.event(stdout: "") == nil && Filee.event(stdout: "not json") == nil)
    }

    @Test func mediaKindFromExtension() {
        #expect(MediaKind.of(url("/a/b.JPG")) == .photo && MediaKind.of(url("/a/b.png")) == .photo)
        #expect(MediaKind.of(url("/a/b.mov")) == .video && MediaKind.of(url("/a/b.mp4")) == .video)
        #expect(MediaKind.of(url("/a/b.txt")) == nil && MediaKind.of(url("/a/noext")) == nil)
    }

    @Test func schedulerRules() {
        func run(_ m: Media) -> Job { var j = job(m); j.state = .running; return j }
        #expect(Scheduler.nextToStart(queued: [job(.photo)], running: [run(.photo)]) != nil)
        #expect(Scheduler.nextToStart(queued: [job(.photo)], running: [run(.photo), run(.photo)]) == nil)  // max 2
        #expect(Scheduler.nextToStart(queued: [job(.video)], running: [run(.photo)]) == nil)  // video waits for idle
        #expect(Scheduler.nextToStart(queued: [job(.video)], running: []) != nil)
        #expect(Scheduler.nextToStart(queued: [job(.photo)], running: [run(.video)]) == nil)  // nothing beside a video
        #expect(Scheduler.nextToStart(queued: [], running: []) == nil)
    }

    @Test func etaNeedsRealProgress() {
        var j = job(.video); j.state = .running; j.startedAt = Date(timeIntervalSince1970: 0)
        j.pct = 5
        #expect(j.eta(now: Date(timeIntervalSince1970: 10)) == nil)
        j.pct = 25
        #expect(j.eta(now: Date(timeIntervalSince1970: 30)) == 90)
        j.pct = 100
        #expect(j.eta(now: Date(timeIntervalSince1970: 30)) == nil)
    }

    @Test func recentKeepsTwentyAndPersists() throws {
        let f = URL(fileURLWithPath: NSTemporaryDirectory() + "recent-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: f) }
        let s = RecentStore(url: f)
        for i in 0..<25 { s.add(RecentItem(name: "f\(i)", outputs: [], date: Date(), ok: true)) }
        #expect(s.items.count == 20 && s.items[0].name == "f24")
        let back = RecentStore(url: f)
        #expect(back.items.count == 20 && back.items[19].name == "f5")
    }
}

@MainActor
private func waitUntil(_ timeout: Double = 8, _ cond: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end { if cond() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
    return cond()
}

@MainActor @Suite struct JobCenterTests {
    private func center(maxActive: Int = 2, script: @escaping (Job) -> String) -> JobCenter {
        JobCenter(store: RecentStore(url: nil), maxActive: maxActive) { j, _ in
            ProcessRunner(executable: "/bin/sh", arguments: ["-c", script(j)], killGrace: 1)
        }
    }

    @Test func doneFlowRecordsRecent() async {
        let c = center { _ in #"echo '{"event":"start","job":"photo","input":"a"}'; echo '{"event":"progress","stage":"mask","pct":40}'; echo '{"event":"done","outputs":["/o/a.png"],"elapsed_s":1}'"# }
        let skipped = c.submit([url("/x/a.jpg"), url("/x/notes.txt"), url("/x/m.mov")], action: .removeBG(.photo), preset: .hevcAlpha)
        #expect(skipped.map(\.lastPathComponent) == ["notes.txt", "m.mov"])
        #expect(await waitUntil { c.jobs.isEmpty && !c.recent.isEmpty })
        #expect(c.recent.count == 1 && c.recent[0].ok && c.recent[0].outputs == ["/o/a.png"] && c.recent[0].name == "a.jpg")
    }

    @Test func errorEventAndSilentCrashBothFail() async {
        let c = center { j in j.input.lastPathComponent == "a.jpg"
            ? #"echo '{"event":"error","code":"E_INPUT","message":"rusak"}'; exit 2"# : "echo kaboom >&2; exit 1" }
        c.submit([url("/x/a.jpg"), url("/x/b.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        #expect(await waitUntil { c.jobs.isEmpty && c.recent.count == 2 })
        let byName = Dictionary(uniqueKeysWithValues: c.recent.map { ($0.name, $0) })
        #expect(byName["a.jpg"]?.ok == false && byName["a.jpg"]?.detail == "rusak")
        #expect(byName["b.jpg"]?.ok == false && byName["b.jpg"]?.detail == "kaboom")
    }

    @Test func cancelRunningStopsProcessAndSkipsRecent() async {
        let c = center { _ in #"echo '{"event":"progress","stage":"mask","pct":10}'; exec sleep 4245"# }
        c.submit([url("/x/a.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        #expect(await waitUntil { c.jobs.first?.pct == 10 })
        c.cancel(c.jobs[0].id)
        #expect(await waitUntil(3) { c.jobs.isEmpty })
        #expect(c.recent.isEmpty)
    }

    @Test func queuedJobsRespectLimitsAndVideoIsExclusive() async {
        let c = center { _ in #"echo '{"event":"progress","stage":"mask","pct":1}'; sleep 0.4; echo '{"event":"done","outputs":[],"elapsed_s":0.4}'"# }
        c.submit([url("/x/1.jpg"), url("/x/2.jpg"), url("/x/3.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        c.submit([url("/x/v.mov")], action: .removeBG(.video), preset: .hevcAlpha)
        var maxRunning = 0, videoWithOthers = false
        let end = Date().addingTimeInterval(10)
        while !c.jobs.isEmpty && Date() < end {
            let running = c.jobs.filter { $0.state == .running }
            maxRunning = max(maxRunning, running.count)
            if running.contains(where: { $0.media == .video }) && running.count > 1 { videoWithOthers = true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(c.jobs.isEmpty && c.recent.count == 4)
        #expect(maxRunning == 2 && !videoWithOthers)
    }

    @Test func cancelQueuedJobNeverSpawns() async {
        let c = center(maxActive: 1) { _ in "sleep 0.3; echo '{\"event\":\"done\",\"outputs\":[],\"elapsed_s\":0}'" }
        c.submit([url("/x/1.jpg"), url("/x/2.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        c.cancel(c.jobs[1].id)
        #expect(c.jobs.count == 1)
        #expect(await waitUntil { c.jobs.isEmpty })
        #expect(c.recent.count == 1)
    }

    @Test func settingsReachTheJobsThatRun() async {
        var seen: [Job] = []
        let c = JobCenter(store: RecentStore(url: nil), maxActive: 4) { j, _ in
            seen.append(j)
            return ProcessRunner(executable: "/bin/sh", arguments: ["-c", #"echo '{"event":"done","outputs":[],"elapsed_s":0}'"#])
        }
        let s = AppSettings(edge: .ketat, video: .mp4Green, outputFolder: url("/out"))
        c.submitRemoveBG([url("/x/a.jpg"), url("/x/v.mov")], settings: s)
        #expect(await waitUntil { c.jobs.isEmpty })
        let photo = seen.first { $0.media == .photo }!, video = seen.first { $0.media == .video }!
        #expect(photo.edge == .ketat && photo.outputDir?.path == "/out")
        #expect(video.edge == .ketat && video.preset == .mp4Green && video.outputDir?.path == "/out")
        let real = FileManager.default.temporaryDirectory.appendingPathComponent("pf-settings-\(UUID().uuidString)")  // conversions stage inside it
        try? FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: real) }
        c.submit([url("/x/b.png")], action: .convert("webp"), preset: .hevcAlpha, settings: AppSettings(outputFolder: real))
        #expect(await waitUntil { c.jobs.isEmpty })
        #expect(seen.last?.action == .convert("webp") && seen.last?.outputDir?.path == real.path)
        // and a destination that cannot be written fails the job with a message instead of crashing or running blind
        c.submit([url("/x/c.png")], action: .convert("webp"), preset: .hevcAlpha, settings: s)
        #expect(c.jobs.isEmpty && c.recent.first?.ok == false && !(c.recent.first?.detail ?? "").isEmpty)
    }

    @Test func startAndFinishHooksFireOncePerJob() async {
        let c = center { _ in #"echo '{"event":"done","outputs":["/o/a.png"],"elapsed_s":0}'"# }
        var started: [String] = [], finished: [Bool] = []
        c.onStart = { started.append($0.input.lastPathComponent) }
        c.onFinish = { _, item in finished.append(item.ok) }
        c.submit([url("/x/a.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        #expect(await waitUntil { c.jobs.isEmpty && !finished.isEmpty })
        #expect(started == ["a.jpg"] && finished == [true])
    }

    @Test func missingToolFailsTheJobInsteadOfCrashing() async {
        struct Boom: Error {}
        let c = JobCenter(store: RecentStore(url: nil)) { _, _ in throw Boom() }
        c.submit([url("/x/a.jpg")], action: .removeBG(.photo), preset: .hevcAlpha)
        #expect(c.jobs.isEmpty && c.recent.count == 1 && !c.recent[0].ok)
    }
}

@Suite struct FileeStagingTests {
    private func tmp() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("pf-stage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func promoteMovesResultsOutWithoutReplacingAndDeletesStaging() throws {
        let dest = try tmp(); defer { try? FileManager.default.removeItem(at: dest) }
        try Data("old".utf8).write(to: dest.appendingPathComponent("a.webp"))
        let job = Job(input: dest.appendingPathComponent("a.png"), action: .convert("webp"))
        let stage = Filee.stagingDir(for: job, destination: dest)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: stage.appendingPathComponent("a.webp"))
        let r = Filee.promote([stage.appendingPathComponent("a.webp").path], from: stage, to: dest)
        #expect(r.error == nil && r.moved == [dest.appendingPathComponent("a (2).webp").path])
        #expect((try? String(contentsOf: dest.appendingPathComponent("a.webp"), encoding: .utf8)) == "old")  // untouched
        #expect((try? String(contentsOf: dest.appendingPathComponent("a (2).webp"), encoding: .utf8)) == "new")
        #expect(!FileManager.default.fileExists(atPath: stage.path))
    }

    @Test func promoteRefusesPathsOutsideStagingAndDiscardOnlyTouchesStagingFolders() throws {
        let dest = try tmp(); defer { try? FileManager.default.removeItem(at: dest) }
        let precious = dest.appendingPathComponent("precious.txt"); try Data("x".utf8).write(to: precious)
        let stage = Filee.stagingDir(for: Job(input: dest.appendingPathComponent("a.png"), action: .convert("webp")), destination: dest)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        let r = Filee.promote([precious.path], from: stage, to: dest)  // a JSON that points elsewhere must not move user files
        #expect(r.moved.isEmpty && r.error != nil && FileManager.default.fileExists(atPath: precious.path))
        Filee.discard(dest)  // not a staging folder: must be left alone
        #expect(FileManager.default.fileExists(atPath: precious.path))
    }
}
