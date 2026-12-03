import Foundation
import Testing
@testable import DonutCore

@Suite struct QuickActionTests {
    @Test func installsAValidWorkflowThatOpensTheAppWithEveryPathUntouched() throws {
        let d = try tmp("qa"); defer { try? FileManager.default.removeItem(at: d) }
        #expect(!QuickAction.isInstalled(servicesDir: d))
        try QuickAction.install(servicesDir: d, register: false)  // never touches the real ~/Library/Services or the pbs database
        try QuickAction.install(servicesDir: d, register: false)  // idempotent: replaces, does not fail
        #expect(QuickAction.isInstalled(servicesDir: d))
        let wf = d.appendingPathComponent("Remove BG Pro.workflow/Contents")
        for f in ["Info.plist", "document.wflow"] {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/plutil"); p.arguments = ["-lint", wf.appendingPathComponent(f).path]
            p.standardOutput = FileHandle.nullDevice; try p.run(); p.waitUntilExit()
            #expect(p.terminationStatus == 0, "\(f)")
        }
        let info = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: wf.appendingPathComponent("Info.plist")), format: nil) as? [String: Any])
        let svc = try #require((info["NSServices"] as? [[String: Any]])?.first)
        #expect((svc["NSMenuItem"] as? [String: String])?["default"] == "Remove BG Pro" && svc["NSMessage"] as? String == "runWorkflowAsService")
        let flow = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: wf.appendingPathComponent("document.wflow")), format: nil) as? [String: Any])
        let action = try #require(((flow["actions"] as? [[String: Any]])?.first?["action"]) as? [String: Any])
        let cmd = try #require((action["ActionParameters"] as? [String: Any])?["COMMAND_STRING"] as? String)
        #expect(cmd.contains("open -g -b app.putaranfile \"$@\"") && !cmd.contains("perl"))
        #expect((flow["workflowMetaData"] as? [String: Any])?["workflowTypeIdentifier"] as? String == "com.apple.Automator.quickAction")
    }
}
