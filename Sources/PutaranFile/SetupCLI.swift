import DonutCore
import Foundation

/// `PutaranFile --doctor` (status, exit 0 when everything is ready, 3 when not) and `PutaranFile --setup` (the same installer as the
/// Popover button, progress on stdout; Ctrl-C cancels cleanly, exit 130).
enum SetupCLI {
    /// Progress arrives from several threads: one line per whole percent, never interleaved.
    private final class Printer: @unchecked Sendable {
        private let lock = NSLock(); private var last = -1
        func line(_ p: Double, _ label: String) {
            lock.lock(); defer { lock.unlock() }
            let pct = Int(p * 100)
            if pct != last { last = pct; print(String(format: "[%3d%%] %@", pct, label)) }
        }
    }

    /// `--profile core|photo|full` (default: what the app is set to, else full, the M5 behaviour).
    static func run(_ cmd: String) async -> Int32 {
        let args = CommandLine.arguments
        let profile = args.firstIndex(of: "--profile").flatMap { args.indices.contains($0 + 1) ? StorageProfile(rawValue: args[$0 + 1]) : nil } ?? .full
        let st = Setup.status(profile: profile)
        for i in st.items {
            print("\(i.ok ? "ok     " : "MISSING") \(i.title): \(i.detail)")
            if let f = i.fix { print("        \(f)") }
        }
        if cmd == "--doctor" { return st.ready ? 0 : 3 }
        if st.ready { print("Semua siap."); return 0 }
        guard st.canPrepare else { print("Tidak ada yang bisa diunduh otomatis: pasang dulu yang ditandai MISSING di atas."); return 3 }

        let printer = Printer()
        let task = Task { try await SetupRunner().run(profile: profile) { printer.line($0, $1) } }
        var sources: [DispatchSourceSignal] = []
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            s.setEventHandler { task.cancel() }
            s.resume(); sources.append(s)
        }
        defer { sources.forEach { $0.cancel() } }
        do {
            try await task.value
            let after = Setup.status(profile: profile)
            print(after.ready ? "Selesai: semua siap." : "Selesai, tetapi masih ada yang belum siap (jalankan --doctor).")
            return after.ready ? 0 : 3
        } catch is CancellationError {
            print("Dibatalkan. Unduhan yang sudah masuk dilanjutkan saat --setup dijalankan lagi.")
            return 130
        } catch {
            print("Gagal: \(error)")
            return 1
        }
    }
}
