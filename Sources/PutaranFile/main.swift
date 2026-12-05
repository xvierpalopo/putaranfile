import AppKit
import DonutCore

// Headless commands: no menu bar app, no windows.
if let cmd = ["--setup", "--doctor"].first(where: CommandLine.arguments.contains) {
    setvbuf(stdout, nil, _IOLBF, 0)
    Task { exit(await SetupCLI.run(cmd)) }
    dispatchMain()
}

if !CommandLine.arguments.contains("--selftest") { SingleInstance.yieldIfDuplicate() }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)  // menu bar only: no Dock icon, never steals focus from Finder
    let delegate = AppDelegate()
    app.delegate = delegate
    if CommandLine.arguments.contains("--selftest") { delegate.onReady = { Task { @MainActor in await SelfTest.run(delegate) } } }
    app.run()
}
