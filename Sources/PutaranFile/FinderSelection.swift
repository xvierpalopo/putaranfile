import AppKit
import CoreServices

/// What Finder has selected, for the gestures that start without a file drag (middle or right button, the global shortcut). Finder drags nothing with those,
/// so the app asks it: one Apple Event, which macOS lets through only after the user allowed PutaranFile to control Finder (System Settings › Privacy › Automation).
/// Nothing is changed in Finder; the script only reads `selection`.
enum FinderSelection {
    enum Access: Equatable { case granted, denied, undetermined, notRunning }
    enum Failure: Error, Equatable {
        case denied, notRunning, nothingSelected, notFinder, failed(String)

        var message: String {
            switch self {
            case .denied: "PutaranFile belum boleh membaca pilihan Finder. Izinkan di System Settings › Privasi & Keamanan › Otomasi › PutaranFile › Finder."
            case .notRunning: "Finder tidak berjalan."
            case .nothingSelected: "Tidak ada file yang terpilih di Finder. Pilih file dulu."
            case .notFinder: "Pintasan ini membaca file terpilih di Finder. Pindah ke Finder atau Desktop dulu."
            case .failed(let why): "Gagal membaca pilihan Finder: \(why)"
            }
        }
    }

    static let finderID = "com.apple.finder"
    /// Is Finder (or the Desktop, which is Finder's) what the user is looking at right now? Cheap: no Apple Event.
    static var isFrontmost: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == finderID }

    private static let queue = DispatchQueue(label: "app.putaranfile.finder-selection", qos: .userInitiated)  // one at a time: NSAppleScript is not reentrant

    /// May this app control Finder? `prompt` shows the system dialog when the question was never answered; it then blocks until the user answers,
    /// so it only runs on the background queue.
    static func access(prompt: Bool) async -> Access {
        await withCheckedContinuation { c in
            queue.async {
                let target = NSAppleEventDescriptor(bundleIdentifier: finderID)
                let st = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, prompt)
                switch st {
                case noErr: c.resume(returning: .granted)
                case OSStatus(errAEEventWouldRequireUserConsent): c.resume(returning: .undetermined)
                case OSStatus(procNotFound): c.resume(returning: .notRunning)
                default: c.resume(returning: .denied)
                }
            }
        }
    }

    private static let source = """
    with timeout of 4 seconds
      tell application "Finder"
        set picked to selection as alias list
        set out to {}
        repeat with f in picked
          set end of out to POSIX path of (f as alias)
        end repeat
        return out
      end tell
    end timeout
    """

    /// The files selected in Finder's front window or on the Desktop (at most `limit`, existing ones only).
    static func read(limit: Int = 200) async -> Result<[URL], Failure> {
        if case .denied = await access(prompt: true) { return .failure(.denied) }
        return await withCheckedContinuation { c in
            queue.async {
                var err: NSDictionary?
                guard let script = NSAppleScript(source: source) else { c.resume(returning: .failure(.failed("skrip tidak valid"))); return }
                let d = script.executeAndReturnError(&err)
                if let err {
                    let code = err[NSAppleScript.errorNumber] as? Int ?? 0
                    c.resume(returning: .failure(code == -1743 ? .denied : code == -600 ? .notRunning : .failed(err[NSAppleScript.errorMessage] as? String ?? "kode \(code)")))
                    return
                }
                let paths = (0..<max(d.numberOfItems, 0)).compactMap { d.atIndex($0 + 1)?.stringValue }
                let urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }.prefix(limit)
                c.resume(returning: urls.isEmpty ? .failure(.nothingSelected) : .success(Array(urls)))
            }
        }
    }
}
