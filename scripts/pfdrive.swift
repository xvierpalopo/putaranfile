// Dev tool for real-screen self-tests (needs Accessibility for the terminal): reads another app's Accessibility tree
// and posts synthetic mouse / key / scroll events. Never part of the app.
// Build: swiftc -O scripts/pfdrive.swift -o <out>/pfdrive
import ApplicationServices
import AppKit
import Foundation

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, a as CFString, &v); return v }
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute as String) as? [AXUIElement] ?? [] }
func s(_ e: AXUIElement, _ a: String) -> String? { attr(e, a) as? String }
func rect(_ e: AXUIElement) -> CGRect? {
    guard let p = attr(e, kAXPositionAttribute as String), let z = attr(e, kAXSizeAttribute as String) else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt); AXValueGetValue(z as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}
func label(_ e: AXUIElement) -> String {
    [s(e, kAXTitleAttribute as String), s(e, kAXDescriptionAttribute as String), s(e, kAXValueAttribute as String), s(e, "AXFilename"), s(e, kAXIdentifierAttribute as String)]
        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " | ")
}
func app(_ id: String) -> AXUIElement? {
    guard let a = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return nil }
    return AXUIElementCreateApplication(a.processIdentifier)
}
func walk(_ e: AXUIElement, _ depth: Int, _ max: Int, _ f: (AXUIElement, Int) -> Bool) {
    if !f(e, depth) || depth >= max { return }
    for k in kids(e) { walk(k, depth + 1, max, f) }
}

func post(_ e: CGEvent?, flags: CGEventFlags = []) { e?.flags = flags; e?.post(tap: .cghidEventTap) }
func mouse(_ type: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, flags: CGEventFlags = []) { post(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: b), flags: flags) }
func sleepS(_ t: Double) { Thread.sleep(forTimeInterval: t) }
func pt(_ a: [String], _ i: Int) -> CGPoint { CGPoint(x: Double(a[i])!, y: Double(a[i + 1])!) }

let a = Array(CommandLine.arguments.dropFirst())
guard let cmd = a.first else { print("commands: trusted | dump <bundle> [depth] | find <bundle> <text> | move x y | click x y | rclick x y | key <code> | scroll <dy> | drag x0 y0 x1 y1 <opt|noopt> | press <bundle> <text>"); exit(2) }

switch cmd {
case "trusted": print(AXIsProcessTrusted() ? "trusted" : "NOT trusted"); exit(AXIsProcessTrusted() ? 0 : 1)
case "dump":
    guard let r = app(a[1]) else { print("not running"); exit(1) }
    walk(r, 0, Int(a.count > 2 ? a[2] : "6") ?? 6) { e, d in
        let f = rect(e).map { "(\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height)))" } ?? ""
        print(String(repeating: "  ", count: d) + (s(e, kAXRoleAttribute as String) ?? "?") + " " + label(e).prefix(80) + " " + f); return true
    }
case "find":  // prints the centre of the first non-menu element whose label contains the text
    guard let r = app(a[1]) else { print("not running"); exit(1) }
    var hit: AXUIElement?
    for w in kids(r) where s(w, kAXRoleAttribute as String) != "AXMenuBar" && (a.count < 4 || s(w, kAXTitleAttribute as String) == a[3]) {
        walk(w, 0, 12) { e, _ in if hit == nil, label(e).contains(a[2]), rect(e) != nil, (rect(e)!.width > 0) { hit = e }; return hit == nil }
        if hit != nil { break }
    }
    guard let h = hit, let f = rect(h) else { print("not found"); exit(1) }
    print("\(Int(f.midX)) \(Int(f.midY)) \(s(h, kAXRoleAttribute as String) ?? "")")
case "press":  // AXPress the first element (anywhere, menus included) whose title equals the text
    guard let r = app(a[1]) else { print("not running"); exit(1) }
    var done = false
    walk(r, 0, 14) { e, _ in
        if !done, (s(e, kAXTitleAttribute as String) == a[2]), (s(e, kAXRoleAttribute as String) ?? "").hasSuffix("MenuItem") { AXUIElementPerformAction(e, kAXPressAction as CFString); done = true }
        return !done
    }
    print(done ? "pressed" : "not found"); exit(done ? 0 : 1)
case "raise":  // bring the window whose title is exactly <text> to the front (never click a window that is not ours)
    guard let r = app(a[1]) else { print("not running"); exit(1) }
    let w = kids(r).first { s($0, kAXTitleAttribute as String) == a[2] }
    guard let w else { print("no such window"); exit(1) }
    AXUIElementPerformAction(w, kAXRaiseAction as CFString); NSRunningApplication.runningApplications(withBundleIdentifier: a[1]).first?.activate()
    print("raised")
case "close":  // press the close button of the window titled <text>
    guard let r = app(a[1]), let w = kids(r).first(where: { s($0, kAXTitleAttribute as String) == a[2] }), let c = attr(w, kAXCloseButtonAttribute as String) else { print("no such window"); exit(1) }
    AXUIElementPerformAction(c as! AXUIElement, kAXPressAction as CFString); print("closed")
case "move": mouse(.mouseMoved, pt(a, 1))
case "click": mouse(.mouseMoved, pt(a, 1)); sleepS(0.1); mouse(.leftMouseDown, pt(a, 1)); sleepS(0.05); mouse(.leftMouseUp, pt(a, 1))
case "rclick": mouse(.mouseMoved, pt(a, 1)); sleepS(0.1); mouse(.rightMouseDown, pt(a, 1), .right); sleepS(0.05); mouse(.rightMouseUp, pt(a, 1), .right)
case "key":
    let code = CGKeyCode(a[1])!
    post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)); sleepS(0.05); post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false))
case "scroll":
    post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(a[1])!, wheel2: 0, wheel3: 0))
case "drag":  // a real drag session: press, (hold Option), move in steps, stay, release at x1,y1 only when asked
    let p0 = pt(a, 1), p1 = pt(a, 3), flags: CGEventFlags = a[5] == "opt" ? .maskAlternate : []
    mouse(.mouseMoved, p0); sleepS(0.2); mouse(.leftMouseDown, p0)
    sleepS(0.15)
    for i in 1...20 { let t = Double(i) / 20; mouse(.leftMouseDragged, CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t), flags: flags); sleepS(0.02) }
    if a.count > 6, a[6] == "hold" { print("holding"); fflush(stdout); sleepS(Double(a[7])!) }
    mouse(.leftMouseUp, p1, flags: flags)
case "session":  // commands from stdin, one per line, so one process can hold the button down across Tab / scroll / screenshots
    // down x y | drag x y [opt] (moves in steps; with opt every event carries Option) | key code | scroll n | sleep s | shot path x y w h | say text | up x y [opt]
    var cur = CGPoint.zero
    while let line = readLine() {
        let t = line.split(separator: " ").map(String.init)
        guard let c = t.first else { continue }
        let opt: CGEventFlags = t.last == "opt" ? .maskAlternate : []
        switch c {
        case "down": cur = pt(t, 1); mouse(.mouseMoved, cur); sleepS(0.2); mouse(.leftMouseDown, cur); sleepS(0.15)
        case "drag":
            let to = pt(t, 1)
            for i in 1...15 { let k = Double(i) / 15; mouse(.leftMouseDragged, CGPoint(x: cur.x + (to.x - cur.x) * k, y: cur.y + (to.y - cur.y) * k), flags: opt); sleepS(0.02) }
            cur = to
        case "wiggle": for i in 0..<6 { mouse(.leftMouseDragged, CGPoint(x: cur.x + Double(i % 2), y: cur.y), flags: opt); sleepS(0.03) }
        case "key": post(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(t[1])!, keyDown: true)); sleepS(0.05); post(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(t[1])!, keyDown: false))
        case "scroll": post(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(t[1])!, wheel2: 0, wheel3: 0))
        case "sleep": sleepS(Double(t[1])!)
        case "shot": let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R", "\(t[2]),\(t[3]),\(t[4]),\(t[5])", t[1]]; try? p.run(); p.waitUntilExit()
        case "say": print(t.dropFirst().joined(separator: " ")); fflush(stdout)
        case "up": cur = pt(t, 1); mouse(.leftMouseUp, cur, flags: opt)
        default: print("bad session line: \(line)")
        }
    }
default: print("unknown command"); exit(2)
}
