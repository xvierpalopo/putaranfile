import AppKit
import Carbon.HIToolbox
import DonutCore

/// The global shortcut, through Carbon's `RegisterEventHotKey`: no Accessibility permission, no event tap, and a combination another app already owns is
/// refused with an error instead of being shared. Nothing runs between presses.
@MainActor
final class GlobalHotkey {
    enum Failure: Equatable { case taken, system(String), other(OSStatus) }

    var onPress: () -> Void = {}
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var registered: Shortcut?

    /// `nil` = registered. A refusal says why in words for the Control Center.
    @discardableResult
    func register(_ sc: Shortcut) -> Failure? {
        unregister()
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let me = Unmanaged.passUnretained(self).toOpaque()
            let st = InstallEventHandler(GetApplicationEventTarget(), { _, _, user in
                guard let user else { return noErr }
                let me = Unmanaged<GlobalHotkey>.fromOpaque(user).takeUnretainedValue()
                DispatchQueue.main.async { MainActor.assumeIsolated { me.onPress() } }
                return noErr
            }, 1, &spec, me, &handler)
            if st != noErr { return .other(st) }
        }
        var r: EventHotKeyRef?
        let st = RegisterEventHotKey(UInt32(sc.keyCode), sc.carbonModifiers, EventHotKeyID(signature: OSType(0x5046_494C) /* 'PFIL' */, id: 1), GetApplicationEventTarget(), 0, &r)
        guard st == noErr, let r else { return st == OSStatus(eventHotKeyExistsErr) ? .taken : .other(st) }
        ref = r; registered = sc
        return nil
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil; registered = nil
    }

    static func explain(_ f: Failure, _ sc: Shortcut) -> String {
        switch f {
        case .taken: return "\(sc.symbols) sudah dipakai app lain. Pilih kombinasi lain."
        case .system(let s): return s
        case .other(let st): return "macOS menolak \(sc.symbols) (kode \(st)). Pilih kombinasi lain."
        }
    }
}

/// The shortcuts macOS itself owns (System Settings › Keyboard › Keyboard Shortcuts), asked from the system rather than guessed.
/// `Shortcut.knownConflict` is the offline list of names; this is the user's real, current configuration.
enum SystemShortcuts {
    /// Carbon modifier bits (cmdKey | shiftKey | optionKey | controlKey): what `CopySymbolicHotKeys` reports (measured: ⌘⇧3 comes back as 0x300).
    private static let carbon = 0x100 | 0x200 | 0x800 | 0x1000

    /// A warning in words when `sc` is one of the enabled symbolic hot keys; nil when it is free.
    static func conflict(for sc: Shortcut) -> String? {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let list = raw?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for e in list {
            guard (e[kHISymbolicHotKeyEnabled as String] as? Bool) == true, let code = e[kHISymbolicHotKeyCode as String] as? Int, code == Int(sc.keyCode),
                  let m = e[kHISymbolicHotKeyModifiers as String] as? Int, m & carbon == Int(sc.carbonModifiers) else { continue }
            return "\(sc.symbols) sudah dipakai pintasan sistem macOS (Pengaturan Sistem › Papan Ketik › Pintasan Papan Ketik)."
        }
        return nil
    }
}
