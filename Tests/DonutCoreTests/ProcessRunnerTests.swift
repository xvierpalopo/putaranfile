import Darwin
import Foundation
import Testing
@testable import DonutCore

private final class Box<T>: @unchecked Sendable {
    private let l = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    func update(_ f: (inout T) -> Void) { l.lock(); f(&v); l.unlock() }
    var value: T { l.lock(); defer { l.unlock() }; return v }
}

private func sh(_ script: String, grace: TimeInterval = 3, env: [String: String] = [:]) -> ProcessRunner {
    ProcessRunner(executable: "/bin/sh", arguments: ["-c", script], environment: env, killGrace: grace)
}

private func pgrepCount(_ pattern: String) -> Int {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", pattern]
    let out = Pipe(); p.standardOutput = out; try? p.run(); p.waitUntilExit()
    return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").count
}

private func gone(_ pid: pid_t) async -> Bool {
    for _ in 0..<40 { if kill(pid, 0) == -1 && errno == ESRCH { return true }; try? await Task.sleep(nanoseconds: 50_000_000) }
    return false
}

@Suite struct ProcessRunnerTests {
    @Test func parsesEventsSplitAcrossChunksAndRejectsGarbage() async throws {
        let script = #"""
        printf '{"event":"start","job":"photo","input":"a.jpg"}\n'
        printf 'Traceback: not json\n{"event":"nope"}\n{"event":"progress","stage":"mask","pct":42}\n{"event":"do'
        printf 'ne","outputs":["x.png"],"elapsed_s":1.5}\n'
        echo oops >&2
        """#
        let events = Box<[JobEvent]>([])
        let out = try await sh(script).run { e in events.update { $0.append(e) } }
        #expect(events.value == [.start(job: "photo", input: "a.jpg"), .progress(stage: "mask", pct: 42),
                                 .done(outputs: ["x.png"], elapsedS: 1.5)])
        #expect(out.malformedLines == 2)
        #expect(out.exitCode == 0 && out.signal == nil && !out.cancelled)
        #expect(out.stderrTail.contains("oops"))
    }

    @Test func nonzeroExitAndStderrAreReported() async throws {
        let out = try await sh("echo boom >&2; exit 3").run { _ in }
        #expect(out.exitCode == 3 && out.stderrTail.contains("boom"))
    }

    @Test func cancelKillsLeaderAndTermIgnoringGrandchild() async throws {
        let pidFile = NSTemporaryDirectory() + "pf-\(UUID().uuidString).pid"
        defer { try? FileManager.default.removeItem(atPath: pidFile) }
        // the grandchild inherits "ignore SIGTERM"; only the group SIGKILL after the leader is reaped can remove it
        let script = #"trap '' TERM; sleep 4242 & echo $! > "$PIDFILE"; trap - TERM; echo '{"event":"start","job":"video","input":"a"}'; wait"#
        let runner = sh(script, env: ["PIDFILE": pidFile])
        let started = DispatchSemaphore(value: 0)
        let t0 = Date()
        let task = Task { try await runner.run { if case .start = $0 { started.signal() } } }
        #expect(started.wait(timeout: .now() + 5) == .success)
        runner.cancel()
        let out = try await task.value
        #expect(out.cancelled && out.signal == SIGTERM)
        #expect(Date().timeIntervalSince(t0) < 2.5)
        let grandchild = pid_t(try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
        #expect(await gone(grandchild))
        #expect(pgrepCount("sleep 4242") == 0)
    }

    @Test func escalatesToSigkillWhenSigtermIsIgnored() async throws {
        let runner = sh(#"trap '' TERM; echo '{"event":"start","job":"video","input":"a"}'; sleep 4243"#, grace: 0.4)
        let started = DispatchSemaphore(value: 0)
        let task = Task { try await runner.run { if case .start = $0 { started.signal() } } }
        #expect(started.wait(timeout: .now() + 5) == .success)
        let t0 = Date()
        runner.cancel()
        let out = try await task.value
        #expect(out.signal == SIGKILL && out.cancelled)
        #expect(Date().timeIntervalSince(t0) >= 0.35)
        #expect(pgrepCount("sleep 4243") == 0)
    }

    @Test func cancelBeforeStartNeverSpawns() async throws {
        let runner = sh("echo should-not-run > /dev/null; sleep 4244")
        runner.cancel()
        let out = try await runner.run { _ in }
        #expect(out.cancelled && out.exitCode == nil && out.signal == nil)
        #expect(pgrepCount("sleep 4244") == 0)
    }

    @Test func missingExecutableThrows() async {
        await #expect(throws: SpawnError.self) { try await ProcessRunner(executable: "/nonexistent/tool").run { _ in } }
    }

    @Test func eventDecodingIsStrict() {
        #expect(JobEvent.decode(line: #"{"event":"cancelled"}"#) == .cancelled)
        #expect(JobEvent.decode(line: #"{"event":"doctor","ok":false,"missing":["models"]}"#) == .doctor(ok: false, missing: ["models"]))
        #expect(JobEvent.decode(line: #"{"event":"progress","stage":"mask","pct":250}"#) == .progress(stage: "mask", pct: 100))
        #expect(JobEvent.decode(line: #"{"event":"progress","stage":"mask"}"#) == nil)  // no pct: not trusted
        #expect(JobEvent.decode(line: "[1,2]") == nil && JobEvent.decode(line: "") == nil)
    }
}
