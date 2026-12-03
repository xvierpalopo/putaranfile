import Darwin
import Foundation

public struct ProcessOutcome: Equatable, Sendable {
    public var exitCode: Int32?  // nil when the process died from a signal
    public var signal: Int32?
    public var cancelled: Bool  // cancel() was called
    public var stderrTail: String
    public var malformedLines: Int
    public var stdout = ""  // only with `captureStdout`: the raw text (first 1 MiB)
}

public struct SpawnError: Error, CustomStringConvertible {
    public let description: String
}

/// The only place a Sidecar is born or killed. One runner = one process, in its own process group, so cancel reaches
/// grandchildren (ffmpeg) too. Nothing outlives `run`: the leader is reaped, then the whole group gets SIGKILL.
public final class ProcessRunner: @unchecked Sendable {
    private static let lock = NSLock()
    private static var live = Set<pid_t>()

    private let executable: String
    private let arguments: [String]
    private let environment: [String: String]
    private let killGrace: TimeInterval
    private let captureStdout: Bool
    private let currentDirectory: String?
    private let stderrEvents: (@Sendable (String) -> JobEvent?)?
    private let state = NSLock()
    private var pid: pid_t = 0
    private var exited = false
    private var cancelRequested = false

    /// `captureStdout`: for tools that print one JSON document at the end (`filee --json`) instead of NDJSON events:
    /// stdout is kept raw in `ProcessOutcome.stdout` and no events are parsed.
    /// `stderrEvents`: how a tool that reports progress on stderr (ffmpeg) turns a line into an event; `filee` (captureStdout)
    /// defaults to its JSON lines. `currentDirectory`: where the tool runs (zip stores names relative to it).
    public init(executable: String, arguments: [String] = [], environment: [String: String] = [:], killGrace: TimeInterval = 3,
                captureStdout: Bool = false, currentDirectory: URL? = nil, stderrEvents: (@Sendable (String) -> JobEvent?)? = nil) {
        self.captureStdout = captureStdout
        self.currentDirectory = currentDirectory?.path
        self.stderrEvents = stderrEvents
        self.executable = executable
        self.arguments = arguments
        self.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        self.killGrace = killGrace
    }

    /// Spawns, streams parsed events to `onEvent` (on a background thread, in order) and returns when the process and
    /// its group are gone. Lines that are not valid events are counted, never trusted.
    public func run(onEvent: @escaping @Sendable (JobEvent) -> Void) async throws -> ProcessOutcome {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                do { cont.resume(returning: try self.runBlocking(onEvent)) } catch { cont.resume(throwing: error) }
            }
        }
    }

    /// SIGTERM to the group now, SIGKILL after `killGrace` if the leader is still there. Safe from any thread, any time.
    public func cancel() {
        state.lock()
        cancelRequested = true
        let p = pid, alive = !exited
        state.unlock()
        guard p > 0, alive else { return }
        killpg(p, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + killGrace) { [self] in
            state.lock(); let still = !exited; state.unlock()
            if still { killpg(p, SIGKILL) }
        }
    }

    /// For applicationWillTerminate: nothing may outlive the app (the sidecar also exits when its parent changes).
    public static func terminateAll() {
        lock.lock(); let pids = live; lock.unlock()
        pids.forEach { killpg($0, SIGTERM) }
        if !pids.isEmpty { usleep(300_000) }
        pids.forEach { killpg($0, SIGKILL) }
    }

    private func runBlocking(_ onEvent: @escaping @Sendable (JobEvent) -> Void) throws -> ProcessOutcome {
        state.lock()
        if cancelRequested { state.unlock(); return ProcessOutcome(exitCode: nil, signal: nil, cancelled: true, stderrTail: "", malformedLines: 0) }
        state.unlock()

        var outFD: [Int32] = [0, 0], errFD: [Int32] = [0, 0]
        guard pipe(&outFD) == 0, pipe(&errFD) == 0 else { throw SpawnError(description: "pipe() failed: \(String(cString: strerror(errno)))") }

        var fa: posix_spawn_file_actions_t?, attr: posix_spawnattr_t?
        posix_spawn_file_actions_init(&fa); posix_spawnattr_init(&attr)
        defer { posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&attr) }
        posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&fa, outFD[1], 1)
        posix_spawn_file_actions_adddup2(&fa, errFD[1], 2)
        if let cwd = currentDirectory { posix_spawn_file_actions_addchdir_np(&fa, cwd) }
        posix_spawnattr_setpgroup(&attr, 0)  // own group: pgid == child pid
        // CLOEXEC_DEFAULT: the child gets only 0/1/2, so concurrent jobs never hold each other's pipes open
        // default signal dispositions + empty mask: a parent that ignores SIGTERM must not make the sidecar un-cancellable
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all); sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attr, &all); posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }

        var child: pid_t = 0
        let rc = posix_spawn(&child, executable, &fa, &attr, argv, envp)
        close(outFD[1]); close(errFD[1])
        guard rc == 0 else {
            close(outFD[0]); close(errFD[0])
            throw SpawnError(description: "cannot start \(executable): \(String(cString: strerror(rc)))")
        }
        Self.lock.lock(); Self.live.insert(child); Self.lock.unlock()
        state.lock(); pid = child; let early = cancelRequested; state.unlock()
        if early { cancel() }  // cancel() raced with the spawn

        let group = DispatchGroup()
        var malformed = 0, tail = Data(), raw = Data()
        group.enter()
        DispatchQueue.global().async {
            defer { group.leave() }
            if self.captureStdout { Self.drain(outFD[0]) { if raw.count < 1 << 20 { raw.append($0) } }; return }
            var lb = LineBuffer()
            let handle = { (line: String) in
                if line.isEmpty { return }
                if let e = JobEvent.decode(line: line) { onEvent(e) } else { malformed += 1 }
            }
            Self.drain(outFD[0]) { lb.append($0).forEach(handle) }
            if let rest = lb.flush() { handle(rest) }
        }
        group.enter()
        DispatchQueue.global().async {
            defer { group.leave() }
            var lb = LineBuffer()
            // filee reports progress as JSON lines on stderr (its stdout is the final document); ffmpeg as key=value lines
            let map: (@Sendable (String) -> JobEvent?)? = self.stderrEvents ?? (self.captureStdout ? { JobEvent.decode(line: $0) } : nil)
            Self.drain(errFD[0]) {
                tail = Data((tail + $0).suffix(4096))
                if let map { lb.append($0).forEach { if let e = map($0) { onEvent(e) } } }
            }
        }

        var status: Int32 = 0
        while waitpid(child, &status, 0) < 0 && errno == EINTR {}
        state.lock(); exited = true; let wasCancelled = cancelRequested; state.unlock()
        killpg(child, SIGKILL)  // stragglers (an orphaned ffmpeg) must not outlive the job; ESRCH when the group is empty
        if group.wait(timeout: .now() + 2) == .timedOut { killpg(child, SIGKILL); group.wait() }
        Self.lock.lock(); Self.live.remove(child); Self.lock.unlock()
        close(outFD[0]); close(errFD[0])

        let sig = status & 0x7f
        return ProcessOutcome(exitCode: sig == 0 ? (status >> 8) & 0xff : nil, signal: sig == 0 ? nil : sig,
                              cancelled: wasCancelled, stderrTail: String(decoding: tail, as: UTF8.self), malformedLines: malformed,
                              stdout: String(decoding: raw, as: UTF8.self))
    }

    private static func drain(_ fd: Int32, _ sink: (Data) -> Void) {
        var buf = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &buf, buf.count)
            if n > 0 { sink(Data(buf[0..<n])) } else if n == 0 || errno != EINTR { return }
        }
    }
}
