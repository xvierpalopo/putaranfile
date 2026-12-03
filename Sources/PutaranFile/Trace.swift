import Foundation

/// Off unless `defaults write app.putaranfile traceFile <path>`: appends one line per Donut/Job event, so a real-screen
/// self-test (scripts/pfdrive.swift) can read what the app did instead of guessing from pixels.
enum Trace {
    private static let path = UserDefaults.standard.string(forKey: "traceFile")

    static func log(_ line: @autoclosure () -> String) {
        guard let path, let data = "\(String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 10000))) \(line())\n".data(using: .utf8) else { return }
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: URL(fileURLWithPath: path)) }
    }
}
