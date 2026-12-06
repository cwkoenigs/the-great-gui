// Drive the signed app's disposable Wiki window using its native accessibility controls.
import AppKit
import ApplicationServices
import Foundation

struct ReplayError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
guard CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]) else { exit(2) }
let receipt = URL(fileURLWithPath: CommandLine.arguments[2])
let app = AXUIElementCreateApplication(pid)

func wait(_ label: String, _ ready: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(90)
    while Date() < deadline, kill(pid, 0) == 0 {
        if ready() { return }
        Thread.sleep(forTimeInterval: 0.15)
    }
    throw ReplayError("Timed out waiting for " + label)
}
func attr(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success ? value : nil
}
func find(_ label: String, roles: [String]) -> AXUIElement? {
    var queue = attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    var i = 0
    while i < queue.count {
        let item = queue[i]
        i += 1
        if roles.contains(attr(item, kAXRoleAttribute) as? String ?? ""),
           [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].contains(where: {
               (attr(item, $0) as? String)?.caseInsensitiveCompare(label) == .orderedSame
           }), attr(item, kAXEnabledAttribute) as? Bool != false { return item }
        queue.append(contentsOf: attr(item, kAXChildrenAttribute) as? [AXUIElement] ?? [])
    }
    return nil
}
func press(_ label: String) throws {
    try wait(label) {
        guard let item = find(label, roles: [kAXButtonRole]) else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
    print("Pressed " + label)
}
func fill(_ label: String, text: String) throws {
    try wait(label) {
        guard let item = find(label, roles: [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]) else { return false }
        _ = AXUIElementSetAttributeValue(item, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return AXUIElementSetAttributeValue(item, kAXValueAttribute as CFString, text as CFString) == .success
    }
}

do {
    var vault: URL?
    try wait("the disposable vault") {
        guard let line = try? String(contentsOf: receipt, encoding: .utf8).components(separatedBy: "\n").first else { return false }
        let folder = URL(fileURLWithPath: line)
        guard folder.lastPathComponent == "Notes", folder.deletingLastPathComponent().lastPathComponent.hasPrefix("the-great-gui-snapshot-")
        else { return false }
        vault = folder
        return true
    }
    guard let vault, let target = NSRunningApplication(processIdentifier: pid), target.bundleIdentifier == "com.cwkoenigs.the-great-gui" else {
        throw ReplayError("Expected a disposable signed Great GUI instance.")
    }
    _ = target.activate()
    try press("Wiki")
    try wait("the open Wiki") { find("New page", roles: [kAXButtonRole]) != nil && FileManager.default.fileExists(atPath: vault.appending(path: "raw").path) }
    let raw = vault.appending(path: "raw/Window trial.txt")
    try "The sample in Tray Delta weighed 24 grams at noon.".write(to: raw, atomically: true, encoding: .utf8)
    let pages = vault.appending(path: "wiki")
    let summary = pages.appending(path: "Source - Window trial.txt.md")
    try press("Sources")
    try press("Window trial.txt")
    try press("Review takeaways")
    try fill("What should the wiki emphasize or reconsider?", text: "Preserve the tray and time of day.")
    try press("Discuss feedback")
    guard !FileManager.default.fileExists(atPath: summary.path) else { throw ReplayError("The summary was filed before approval.") }
    try press("File into wiki")
    try wait("the saved source") { FileManager.default.fileExists(atPath: summary.path) }
    try press("Ask")
    try fill("Ask a question about these pages", text: "How many grams did Tray Delta weigh?")
    try press("Ask wiki")
    try press("Save answer as page…")
    try fill("Page title", text: "Tray analysis")
    try press("Save page")
    try wait("the cited analysis") {
        let saved = try? String(contentsOf: pages.appending(path: "Tray analysis.md"), encoding: .utf8)
        return saved?.contains("24") == true && saved?.contains("[[") == true && saved?.contains("wiki-kind: Analyses") == true
    }
    try press("Graph")
    try press("Review")
    try press("Review wiki")
    try wait("the lint log entry") {
        (try? String(contentsOf: pages.appending(path: "log.md"), encoding: .utf8))?.contains("] lint | ") == true
    }
    try press("Wiki files")
    try press("Activity")
    print("Passed the offline native window workflow.")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
