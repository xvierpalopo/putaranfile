import Foundation
import UniformTypeIdentifiers

public enum MediaKind {
    public static func of(_ url: URL) -> Media? {
        if url.pathExtension.lowercased() == "mkv" { return .video }  // macOS does not file .mkv under public.movie; smart-rembg reads it through ffmpeg
        guard let t = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if t.conforms(to: .image) { return .photo }
        if t.conforms(to: .movie) { return .video }
        return nil
    }
}

public struct OutputPlan: Equatable, Sendable {
    public let argument: URL  // value for `-o` (a file for photo, a stem for video)
    public let files: [URL]  // what the sidecar will write
}

public enum OutputNaming {
    /// `<name>_removebg[ n]` next to the source (or in `outputDir`); never overwrites an existing file.
    public static func plan(input: URL, media: Media, preset: VideoPreset, outputDir: URL? = nil,
                            exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> OutputPlan {
        let dir = outputDir ?? input.deletingLastPathComponent(), name = input.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let base = "\(name)_removebg" + (n == 1 ? "" : " \(n)")
            let stem = dir.appendingPathComponent(base)
            let files = media == .photo ? [dir.appendingPathComponent(base + ".png")]
                                        : [dir.appendingPathComponent("\(base)_\(preset.outputSuffix).\(preset.fileExtension)")]
            if !files.contains(where: exists) { return OutputPlan(argument: media == .photo ? files[0] : stem, files: files) }
            n += 1
        }
    }
}

extension OutputNaming {
    /// Where a Job writes. Everything but Remove BG works in a hidden staging folder next to the destination (see `Filee.stagingDir`).
    /// `files`: ffmpeg and zip write exactly that file in staging; `filee` names its own file, so for it this is only a guess.
    public static func plan(for job: Job) -> OutputPlan {
        if case .removeBG(let m) = job.action { return plan(input: job.input, media: m, preset: job.preset, outputDir: job.outputDir) }
        let dest = job.outputDir ?? job.input.deletingLastPathComponent()
        let staging = Filee.stagingDir(for: job, destination: dest)
        let exact = job.engine == .ffmpeg || job.engine == .zip
        return OutputPlan(argument: staging, files: [(exact ? staging : dest).appendingPathComponent(Compress.outputName(job))])
    }
}

public enum Sidecar {
    public static func arguments(for job: Job, plan: OutputPlan) -> [String] {
        let device = job.device == .auto ? [] : ["--device", job.device.rawValue]  // auto is smart-rembg's own default
        switch (job.action, job.engine) {
        case (.removeBG(.photo), _):
            return ["photo", job.input.path, "-o", plan.argument.path, "--edge-mode", job.edge.rawValue] + device
        case (.removeBG(.video), _):
            return ["video", job.input.path, "-o", plan.argument.path, "--format", job.preset.rawValue, "--edge-mode", job.edge.rawValue] + device
        case (_, .ffmpeg): return Compress.ffmpegArguments(job, output: plan.files[0])
        case (.zip, _):
            // names relative to the folder they share (./ so a name starting with "-" is not an option); no .DS_Store, never our own staging
            return ["-r", "-y", "-q", plan.files[0].path] + job.inputs.map { "./" + $0.lastPathComponent } + ["-x", "*.DS_Store", "*" + Filee.stagingPrefix + "*"]
        default: return Compress.fileeArguments(job, staging: plan.argument)
        }
    }

    /// The process that runs `job`. Throws `ToolMissing` when its program is not there.
    public static func runner(for job: Job, plan: OutputPlan) throws -> ProcessRunner {
        let args = arguments(for: job, plan: plan)
        switch job.engine {
        case .rembg:
            guard let t = locate() else { throw ToolMissing(name: "AI Hapus Latar") }
            // the interpreter that has what THIS job needs (the bundled Python, or a v0.2.0 venv for video); a dev checkout falls back to its own .venv
            let video: Bool = { if case .removeBG(.video) = job.action { return true } else { return false } }()
            let engine = Runtime.engine(markers: Setup.engineMarkers(video ? .full : .photo))
            if engine == nil, Runtime.bundled() != nil { throw ToolMissing(name: video ? "AI Hapus Latar Video" : "AI Hapus Latar Foto") }
            return ProcessRunner(executable: t.path, arguments: args, environment: Runtime.environment(engine: engine))
        case .filee:
            guard let t = locateFilee() else { throw ToolMissing(name: "Konverter file (filee)") }
            return ProcessRunner(executable: t.path, arguments: args, environment: Runtime.environment(), captureStdout: true)
        case .ffmpeg:
            guard let t = locateFFmpeg() else { throw ToolMissing(name: "FFmpeg") }
            let progress = FFmpegProgress()
            return ProcessRunner(executable: t.path, arguments: args, environment: Runtime.environment(), stderrEvents: { progress.event($0) })
        case .zip:
            return ProcessRunner(executable: "/usr/bin/zip", arguments: args, currentDirectory: job.input.deletingLastPathComponent())
        }
    }

    /// How a Job that printed no events of its own ended: filee's JSON document, or the exit status of ffmpeg and zip.
    /// nil for Remove BG (its events say it) and when filee printed no document (the caller then reports stderr).
    static func event(for job: Job, plan: OutputPlan, outcome o: ProcessOutcome) -> JobEvent? {
        switch job.engine {
        case .rembg: return nil
        case .filee: return Filee.event(stdout: o.stdout)
        case .ffmpeg, .zip:
            let made = plan.files.filter { FileManager.default.fileExists(atPath: $0.path) }
            if o.exitCode == 0, !made.isEmpty { return .done(outputs: made.map(\.path), elapsedS: 0) }
            // the last line that is not a `-progress` key=value pair
            let why = o.stderrTail.split(separator: "\n").last { $0.range(of: "^[a-z_0-9]+=", options: .regularExpression) == nil }
            return .error(code: "E_TOOL", message: why.map(String.init) ?? "Proses berhenti tanpa hasil (kode \(o.exitCode.map(String.init) ?? "?")).")
        }
    }

    /// ffmpeg from `~/Library/Application Support/PutaranFile/bin`, Homebrew or `/usr/local`; `PUTARANFILE_FFMPEG` overrides.
    public static func locateFFmpeg(env: [String: String] = Runtime.processEnv) -> URL? { Runtime.ffmpeg(env: env) }

    /// `relative` is the executable's path inside a `tools`-shaped dir. Searched in this order: `PUTARANFILE_TOOLS`, the bundled runtime, the runtime
    /// home (`Runtime.home`, where First-Run Setup installs everything), and, only when running from a build folder rather than
    /// from an installed `.app` (and no `PUTARANFILE_HOME` override), the repo's `tools/` above the binary and the cwd.
    public static func locate(_ relative: String = "smart-rembg/smart-rembg", env: [String: String] = Runtime.processEnv) -> URL? {
        var roots = env["PUTARANFILE_TOOLS"].map { [URL(fileURLWithPath: $0)] } ?? []
        if let b = Runtime.bundled(env: env) { roots.append(b) }  // layer 1: the app package; then app data
        roots.append(Runtime.home(env: env))
        if env["PUTARANFILE_HOME"] == nil, Bundle.main.bundleURL.pathExtension != "app" {
            for start in [URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent(),
                          URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
                var d = start
                for _ in 0..<6 { roots.append(d.appendingPathComponent("tools")); d.deleteLastPathComponent() }
            }
        }
        return roots.map { $0.appendingPathComponent(relative) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public static func locateFilee(env: [String: String] = Runtime.processEnv) -> URL? {
        locate(Filee.relativePath, env: env)
    }
}

public struct Job: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let inputs: [URL]  // one file, except Merge and ZIP (all of them go into one result)
    public let action: Action
    public let preset: VideoPreset
    public let edge: EdgeMode
    public let level: CompressLevel
    public let outputDir: URL?
    public let device: DeviceMode
    public let resolution: VideoResolution  // the size a video is converted or compressed to; Asli = untouched
    public var state = JobState.queued
    public var stage = ""
    public var pct = 0.0
    public var startedAt: Date?

    public init(inputs: [URL], action: Action, preset: VideoPreset = .hevcAlpha, edge: EdgeMode = .standar,
                level: CompressLevel = .seimbang, outputDir: URL? = nil, device: DeviceMode = .auto, resolution: VideoResolution = .asli) {
        self.inputs = inputs; self.action = action; self.preset = preset; self.edge = edge; self.level = level; self.outputDir = outputDir
        self.device = device; self.resolution = resolution
    }

    public init(input: URL, action: Action, preset: VideoPreset = .hevcAlpha, edge: EdgeMode = .standar,
                level: CompressLevel = .seimbang, outputDir: URL? = nil, device: DeviceMode = .auto, resolution: VideoResolution = .asli) {
        self.init(inputs: [input], action: action, preset: preset, edge: edge, level: level, outputDir: outputDir, device: device, resolution: resolution)
    }

    public var input: URL { inputs[0] }
    /// The media type of a Remove BG job; nil for everything else.
    public var media: Media? { if case .removeBG(let m) = action { m } else { nil } }
    /// Only Remove BG reports steady progress from the start; the others spin until their tool reports its first fraction.
    public var isIndeterminate: Bool { engine != .rembg && pct == 0 }
    /// What the Popover says while it runs.
    public var verb: String {
        switch action {
        case .removeBG: "Memproses"
        case .convert(let f): f == "folder" ? "Mengekstrak" : "Mengonversi"
        case .compress, .zip: "Mengompres"
        case .merge: "Menggabung"
        }
    }
    public var title: String {
        switch action {
        case .removeBG(.photo): "Remove BG"
        case .removeBG(.video): "Remove BG · \(preset.shortTitle)"
        case .convert(let f): f == "folder" ? "Extract" : "Ke \(FormatCatalog.title(f))" + (Compress.resizes(self) ? " · \(resolution.shortTitle)" : "")
        case .compress: "Kompres · \(level.title)" + (Compress.resizes(self) ? " · \(resolution.shortTitle)" : "")
        case .merge: "Merge PDF"
        case .zip: "Kompres ZIP"
        }
    }

    /// Remaining seconds, linear extrapolation; nil until there is enough progress to be honest about it.
    public func eta(now: Date = Date()) -> TimeInterval? {
        guard state == .running, !isIndeterminate, pct >= 8, pct < 100, let s = startedAt else { return nil }
        return now.timeIntervalSince(s) * (100 - pct) / pct
    }
}

public struct RecentItem: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var outputs: [String]
    public var date: Date
    public var ok: Bool
    public var detail: String?
    public var label: String?  // what was done, e.g. "Remove BG", "Ke WEBP"
}

public final class RecentStore {
    public static let limit = 20
    private let url: URL?
    public private(set) var items: [RecentItem]

    /// `url == nil` keeps it in memory only (tests).
    public init(url: URL?) {
        self.url = url
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        items = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? dec.decode([RecentItem].self, from: $0) } ?? []
    }

    public static var standard: RecentStore {
        let dir = Runtime.home()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return RecentStore(url: dir.appendingPathComponent("recent.json"))
    }

    public func add(_ item: RecentItem) {
        items = Array(([item] + items).prefix(Self.limit))
        guard let url else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(items).write(to: url, options: .atomic)
    }
}

public enum Scheduler {
    /// FIFO. Max `maxActive` at once; a video runs alone (RAM/GPU), and nothing starts while one runs.
    public static func nextToStart(queued: [Job], running: [Job], maxActive: Int = 2) -> Job? {
        guard let head = queued.first else { return nil }
        if running.contains(where: { $0.media == .video }) { return nil }
        if head.media == .video { return running.isEmpty ? head : nil }
        return running.count < maxActive ? head : nil
    }
}

@MainActor
public final class JobCenter: ObservableObject {
    @Published public private(set) var jobs: [Job] = []  // queued + running
    @Published public private(set) var recent: [RecentItem]
    private let store: RecentStore
    private let maxActive: Int
    private let makeRunner: (Job, OutputPlan) throws -> ProcessRunner
    private var runners: [UUID: ProcessRunner] = [:]
    private var terminal: [UUID: JobEvent] = [:]

    public init(store: RecentStore, maxActive: Int = 2, makeRunner: @escaping (Job, OutputPlan) throws -> ProcessRunner) {
        self.store = store; self.recent = store.items; self.maxActive = maxActive; self.makeRunner = makeRunner
    }

    /// Fires on the main actor when a Job starts / ends (Recent item included): notifications, menu bar icon.
    public var onStart: (Job) -> Void = { _ in }
    public var onFinish: (Job, RecentItem) -> Void = { _, _ in }

    /// Queues one Job per file the Action applies to (Merge and ZIP: one Job for all of them); returns the files it skipped
    /// (Remove BG: not that kind of media. Kompres: nothing to shrink. Merge: not a PDF. ZIP: not all in one folder).
    /// `preset` is the video format (a Slice carries its own); edge mode, compression level and output folder come from `settings`.
    @discardableResult
    public func submit(_ files: [URL], action: Action, preset: VideoPreset, settings: AppSettings = AppSettings()) -> [URL] {
        func job(_ f: [URL]) -> Job {
            Job(inputs: f, action: action, preset: preset, edge: settings.edge, level: settings.compress, outputDir: settings.outputFolder, device: settings.device,
                resolution: settings.videoResolution)
        }
        var skipped: [URL] = []
        switch action {
        case .merge:
            let pdfs = files.filter { FileClass.of($0) == .pdf }
            skipped = files.filter { FileClass.of($0) != .pdf }
            if pdfs.count > 1 { jobs.append(job(pdfs)) } else { skipped = files }
        case .zip:
            if Set(files.map { $0.deletingLastPathComponent().standardizedFileURL.path }).count == 1 { jobs.append(job(files)) } else { skipped = files }
        default:
            for f in files {
                if case .removeBG(let m) = action, MediaKind.of(f) != m { skipped.append(f); continue }
                if case .compress = action, !Compress.supports(f) { skipped.append(f); continue }
                jobs.append(job([f]))
            }
        }
        pump()
        return skipped
    }

    /// Remove BG on whatever mix of photos and videos was given (video format from `settings`); returns the files that are neither.
    @discardableResult
    public func submitRemoveBG(_ files: [URL], settings: AppSettings) -> [URL] {
        let skipped = files.filter { MediaKind.of($0) == nil }
        for m in [Media.photo, .video] { submit(files.filter { MediaKind.of($0) == m }, action: .removeBG(m), preset: settings.video, settings: settings) }
        return skipped
    }

    public func cancel(_ id: UUID) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        if let r = runners[id] { r.cancel() } else { jobs.remove(at: i) }  // queued: never started, nothing to kill
    }

    public func cancelAll() { jobs.map(\.id).forEach(cancel) }

    private func pump() {
        while let next = Scheduler.nextToStart(queued: jobs.filter { $0.state == .queued },
                                               running: jobs.filter { $0.state == .running }, maxActive: maxActive) {
            start(next)
        }
    }

    private func start(_ job: Job) {
        let plan = OutputNaming.plan(for: job)
        let runner: ProcessRunner
        do {
            if job.engine != .rembg { try FileManager.default.createDirectory(at: plan.argument, withIntermediateDirectories: true) }
            runner = try makeRunner(job, plan)
        } catch {
            Filee.discard(plan.argument)
            update(job.id) { $0.state = .failed }
            finish(job.id, plan: plan, outcome: nil, failure: "\(error)")
            return
        }
        runners[job.id] = runner
        update(job.id) { $0.state = .running; $0.startedAt = Date() }
        onStart(job)
        let id = job.id
        Task.detached {
            // main-queue hops keep events and the final outcome in order
            do {
                let outcome = try await runner.run { e in DispatchQueue.main.async { MainActor.assumeIsolated { self.apply(e, id) } } }
                DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(id, plan: plan, outcome: outcome, failure: nil) } }
            } catch {
                DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(id, plan: plan, outcome: nil, failure: "\(error)") } }
            }
        }
    }

    private func apply(_ e: JobEvent, _ id: UUID) {
        switch e {
        case .progress(let stage, let pct): update(id) { $0.stage = stage; $0.pct = max($0.pct, pct) }  // never goes backwards
        case .done, .error, .cancelled: terminal[id] = e
        default: break
        }
    }

    private func finish(_ id: UUID, plan: OutputPlan, outcome: ProcessOutcome?, failure: String?) {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        var ev = terminal.removeValue(forKey: id)
        if ev == nil, let o = outcome, !o.cancelled { ev = Sidecar.event(for: job, plan: plan, outcome: o) }  // filee: one JSON document, not events
        runners[id] = nil
        var item = RecentItem(name: job.input.lastPathComponent, outputs: plan.files.map(\.path), date: Date(), ok: false, label: job.title)
        switch ev {
        case .done(let outputs, _): item.ok = true; item.outputs = outputs
        case .error(_, let m): item.detail = m
        case .cancelled: item.detail = nil
        default:
            if outcome?.cancelled == true { break }
            item.detail = failure ?? ((outcome?.stderrTail.split(separator: "\n").last).map(String.init)
                ?? "Proses berhenti tanpa hasil (kode \(outcome?.exitCode.map(String.init) ?? "?"))")
        }
        let cancelled = outcome?.cancelled == true || ev == .cancelled
        if job.engine != .rembg {  // finished results leave staging; a cancelled or failed run leaves nothing at all
            let dest = job.outputDir ?? job.input.deletingLastPathComponent()
            if item.ok, let why = Compress.noGain(job, outputs: item.outputs) {
                item.ok = false; item.detail = why; Filee.discard(plan.argument)
            } else if item.ok {
                let r = Filee.promote(item.outputs, from: plan.argument, to: dest)
                item.outputs = r.moved
                if let e = r.error { item.ok = r.moved.isEmpty ? false : item.ok; item.detail = e }
            } else { Filee.discard(plan.argument) }
        }
        jobs.removeAll { $0.id == id }
        if item.ok || !cancelled { store.add(item); recent = store.items; onFinish(job, item) }
        pump()
    }

    private func update(_ id: UUID, _ f: (inout Job) -> Void) {
        if let i = jobs.firstIndex(where: { $0.id == id }) { f(&jobs[i]) }
    }
}
