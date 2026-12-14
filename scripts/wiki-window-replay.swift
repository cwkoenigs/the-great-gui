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
func find(_ label: String, roles: [String], partial: Bool = false) -> AXUIElement? {
    var queue = attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    var i = 0
    while i < queue.count {
        let item = queue[i]
        i += 1
        if roles.contains(attr(item, kAXRoleAttribute) as? String ?? ""),
           [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXValueAttribute].contains(where: {
               guard let text = attr(item, $0) as? String else { return false }
               return partial ? text.localizedCaseInsensitiveContains(label) : text.caseInsensitiveCompare(label) == .orderedSame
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
func key(_ code: CGKeyCode, flags: CGEventFlags = []) throws {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        throw ReplayError("The disposable test window lost focus.")
    }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

func chooseFile(_ file: URL) throws {
    try wait("the source picker") { find("Cancel", roles: [kAXButtonRole]) != nil }
    try key(5, flags: [.maskCommand, .maskShift]) // Go to Folder
    try wait("the path field") {
        guard let focused = attr(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let field = focused as! AXUIElement
        guard attr(field, kAXIdentifierAttribute) as? String == "PathTextField" else { return false }
        return AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, file.path as CFString) == .success
    }
    try wait("the matching file in Go to Folder") {
        find(file.lastPathComponent, roles: [kAXStaticTextRole], partial: true) != nil
    }
    try key(36) // Return to the picker with the matching file selected
    try press("Choose source")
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
    guard let vault else { throw ReplayError("Expected a disposable vault.") }
    try wait("the signed Great GUI window") {
        guard let target = NSRunningApplication(processIdentifier: pid), target.isFinishedLaunching,
              target.bundleIdentifier == "com.cwkoenigs.the-great-gui" else { return false }
        return target.activate()
    }
    try press("Wiki")
    try wait("the open Wiki") { find("New page", roles: [kAXButtonRole]) != nil && FileManager.default.fileExists(atPath: vault.appending(path: "raw").path) }
    try press("log.md")
    try wait("the log file") { find("wiki/log.md", roles: [kAXStaticTextRole]) != nil }
    try press("SCHEMA.md")
    try wait("the schema file") { find("Edit schema", roles: [kAXButtonRole]) != nil }
    try press("index.md")
    try wait("the index file") { find("wiki/index.md", roles: [kAXStaticTextRole]) != nil }
    let source = receipt.deletingLastPathComponent().appending(path: "Window trial.txt")
    try "The sample in Tray Delta weighed 24 grams at noon.".write(to: source, atomically: true, encoding: .utf8)
    let pages = vault.appending(path: "wiki")
    let summary = pages.appending(path: "Source - Window trial.txt.md")
    try press("Ingest source…")
    try chooseFile(source)
    try press("Review takeaways")
    try fill("What should the wiki emphasize or reconsider?", text: "Preserve the tray and time of day.")
    try press("Discuss feedback")
    guard !FileManager.default.fileExists(atPath: summary.path) else { throw ReplayError("The summary was filed before approval.") }
    try press("Ingest into wiki")
    try wait("the saved source") { FileManager.default.fileExists(atPath: summary.path) }
    try press("log.md")
    try wait("the visible ingest log") { find("ingest | Window trial.txt", roles: [kAXStaticTextRole], partial: true) != nil }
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
    try press("Assistant")
    try press("Apple on-device")
    try fill("Message Apple on-device", text: "What did the tray weigh on this page? Answer in one sentence.")
    try press("Send")
    try wait("Apple's reply") { find("Save reply as page…", roles: [kAXButtonRole]) != nil }
    try press("Codex")
    try wait("the Codex launch control") { find("Start Codex CLI", roles: [kAXButtonRole]) != nil }
    try press("Cortex")
    try wait("the Cortex launch control") { find("Start Cortex CLI", roles: [kAXButtonRole]) != nil }
    try press("Hide assistant")
    try press("Assistant")
    try press("Apple on-device")
    try press("Save reply as page…")
    try fill("Page title", text: "Tray conversation")
    try press("Save page")
    try wait("the filed Apple reply") {
        (try? String(contentsOf: pages.appending(path: "Tray conversation.md"), encoding: .utf8))?.contains("24") == true
    }
    try press("Hide assistant")
    try press("Graph")
    try press("Review")
    try press("Review wiki")
    try wait("the lint log entry") {
        (try? String(contentsOf: pages.appending(path: "log.md"), encoding: .utf8))?.contains("] lint | ") == true
    }
    try press("Revisions")
    try wait("local revisions") { find("Save local revision", roles: [kAXButtonRole]) != nil }
    try press("Pages")
    try press("log.md")
    print("Passed the offline native window workflow.")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
