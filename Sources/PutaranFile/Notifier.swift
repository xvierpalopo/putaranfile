import AppKit
import DonutCore
import UserNotifications

/// macOS notifications when a Job starts and ends; clicking the end one shows the result in Finder.
/// Notifications need an app bundle (bundle.sh); run as a bare binary this is silent.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter?
    private var asked = false

    override init() {
        center = Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
        super.init()
        center?.delegate = self
    }

    var isAvailable: Bool { center != nil }

    private func post(id: UUID, title: String, body: String, outputs: [String] = [], sound: Bool) {
        guard let center else { return }
        if !asked { asked = true; center.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.userInfo = ["outputs": outputs]
        if sound { c.sound = .default }
        // same identifier as the "started" one: the result replaces it instead of piling up
        center.add(UNNotificationRequest(identifier: id.uuidString, content: c, trigger: nil))
    }

    func start(_ job: Job) {
        post(id: job.id, title: "Memproses \(job.input.lastPathComponent)", body: job.title, sound: false)
    }

    func finish(_ job: Job, _ item: RecentItem) {
        if item.ok {
            post(id: job.id, title: "Selesai: \(job.input.lastPathComponent)", body: "\(job.title). Klik untuk menampilkan di Finder.", outputs: item.outputs, sound: true)
        } else {
            post(id: job.id, title: "Gagal: \(job.input.lastPathComponent)", body: item.detail ?? "Proses berhenti tanpa hasil.", sound: true)
        }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let outs = r.notification.request.content.userInfo["outputs"] as? [String] ?? []
        let urls = outs.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        if !urls.isEmpty { await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting(urls) } }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
