import Foundation

/// Finder > right click > Quick Actions > "Remove BG Pro": a small Automator workflow in `~/Library/Services` that hands the selected files to
/// PutaranFile with `open -g -b app.putaranfile "$@"` (finds the app wherever it is, starts it cold or delivers to the running one, passes every path
/// untouched). The app itself has no `NSServices`: two entries with one title was the M3 ambiguity. Same files as `scripts/install-quick-action.sh`.
public enum QuickAction {
    public static let name = "Remove BG Pro"
    static let script = "[ \"$#\" -gt 0 ] || exit 0\nexec /usr/bin/open -g -b app.putaranfile \"$@\"\n"
    /// System Settings > Extensions > Finder: where macOS 14 keeps the per-user switch that cannot be set from a script.
    public static let settingsURL = "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.finder.SyncExtension"

    public static var servicesDir: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Services") }

    public static func isInstalled(servicesDir: URL = servicesDir) -> Bool {
        FileManager.default.fileExists(atPath: servicesDir.appendingPathComponent(name + ".workflow/Contents/document.wflow").path)
    }

    static func plist(_ o: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: o, format: .xml, options: 0) }

    static func infoPlist() throws -> Data {
        try plist(["NSServices": [[
            "NSMenuItem": ["default": name], "NSMessage": "runWorkflowAsService",
            "NSRequiredContext": ["NSApplicationIdentifier": "com.apple.finder"],
            "NSSendFileTypes": ["public.image", "public.movie"],
        ] as [String: Any]]])
    }

    static func workflow() throws -> Data {
        let action: [String: Any] = [
            "AMAccepts": ["Container": "List", "Optional": true, "Types": ["com.apple.cocoa.string"]] as [String: Any],
            "AMActionVersion": "2.0.3", "AMApplication": ["Automator"],
            "AMParameterProperties": ["COMMAND_STRING": [String: Any](), "CheckedForUserDefaultShell": [String: Any](), "inputMethod": [String: Any](), "shell": [String: Any](), "source": [String: Any]()],
            "AMProvides": ["Container": "List", "Types": ["com.apple.cocoa.string"]] as [String: Any],
            "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action", "ActionName": "Run Shell Script",
            "ActionParameters": ["COMMAND_STRING": script, "CheckedForUserDefaultShell": true, "inputMethod": 1, "shell": "/bin/zsh", "source": ""] as [String: Any],
            "BundleIdentifier": "com.apple.RunShellScript", "CFBundleVersion": "2.0.3", "CanShowSelectedItemsWhenRun": false, "CanShowWhenRun": true,
            "Category": ["AMCategoryUtilities"], "Class Name": "RunShellScriptAction", "InputUUID": UUID().uuidString, "Keywords": ["Shell", "Script"],
            "OutputUUID": UUID().uuidString, "UUID": UUID().uuidString, "UnlocalizedApplications": ["Automator"], "arguments": [String: Any](), "isViewVisible": 1,
        ]
        return try plist([
            "AMApplicationBuild": "523", "AMApplicationVersion": "2.10", "AMDocumentVersion": "2",
            "actions": [["action": action]], "connectors": [String: Any](),
            "workflowMetaData": ["serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject", "serviceOutputTypeIdentifier": "com.apple.Automator.nothing",
                                 "serviceProcessesInput": 0, "workflowTypeIdentifier": "com.apple.Automator.quickAction"] as [String: Any],
        ])
    }

    /// Writes the workflow. `register` also switches it on for the context menu and refreshes the Services database (`pbs`), the two steps a
    /// hand-made workflow needs; tests pass false so they never touch the user's real Services.
    public static func install(servicesDir: URL = servicesDir, register: Bool = true) throws {
        let fm = FileManager.default, dir = servicesDir.appendingPathComponent(name + ".workflow"), contents = dir.appendingPathComponent("Contents")
        try fm.createDirectory(at: servicesDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try infoPlist().write(to: contents.appendingPathComponent("Info.plist"))
        try workflow().write(to: contents.appendingPathComponent("document.wflow"))
        guard register else { return }
        let status = "{ \"enabled_context_menu\" = 1; \"enabled_services_menu\" = 1; \"presentation_modes\" = { ContextMenu = 1; FinderPreview = 1; ServicesMenu = 1; TouchBar = 1; }; }"
        for (exe, args) in [("/usr/bin/defaults", ["write", "pbs", "NSServicesStatus", "-dict-add", "\"(null) - \(name) - runWorkflowAsService\"", status]),
                            ("/System/Library/CoreServices/pbs", ["-update"])] {
            let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
        }
    }
}
