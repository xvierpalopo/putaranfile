import AppKit
import DonutCore

/// One PutaranFile per bundle id. LaunchServices already does this for a click, Spotlight, `open`: it activates the running app and sends it a "reopen".
/// A binary started directly (a terminal, a script) is the only way to get a second process: it hands over to the first one and quits at once.
enum SingleInstance {
    private static var name: Notification.Name? { Bundle.main.bundleIdentifier.map { .init("\($0).showControlCenter") } }

    /// Another live process of THIS app (same bundle id), if any. A bare `swift run` binary has no bundle id and is never a duplicate.
    static func other() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    /// Called before anything is built. A silent start (`--background`, a second login item) just ends; any other start asks the first process for its window.
    static func yieldIfDuplicate() {
        guard other() != nil, let name else { return }
        if !CommandLine.arguments.contains(LaunchMode.backgroundFlag) {
            DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
            Thread.sleep(forTimeInterval: 0.25)  // the notification must leave the process before it does
        }
        exit(0)
    }

    /// The first process listens for that request.
    static func listen(_ show: @escaping () -> Void) {
        guard let name else { return }
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { _ in show() }
    }
}
