import Foundation
import Registry

/// Published by the dependency updater only after the selected tools and app build successfully.
struct InternalApps: Decodable {
    var sources: [String: String] = [:]
    var bin: String?
    var renderer: String?
    var updatedAt: TimeInterval?

    static func installed(environment: [String: String] = ProcessInfo.processInfo.environment) -> Self {
        let folder = environment["GREAT_GUI_INTERNAL_APPS"].map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
        } ?? URL.applicationSupportDirectory.appending(path: "the-great-gui/Internal Apps")
        guard let data = try? Data(contentsOf: folder.appending(path: "active.json")),
              let installed = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return installed
    }

    func apply(to environment: inout [String: String]) {
        if let bin { environment["PATH"] = bin + ":" + (environment["PATH"] ?? "") }
        if let renderer { environment["DS_DOCS_SHELL"] = renderer }
    }

    // Login profiles may reorder PATH after launch. Give Docs the same tool selection as the guide.
    func loginCommand(_ command: String) -> String {
        guard let bin else { return command }
        return "export PATH=" + Registry.shellQuote(bin) + ":\"$PATH\"\n" + command
    }

    static func repositoryFolder(_ source: String) throws -> URL {
        let bundle = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.url(forResource: "the-great-gui_GreatGUI", withExtension: "bundle").flatMap(Bundle.init(url:))
            : Bundle.module
        guard let helper = bundle?.url(forResource: "checkout_source", withExtension: "py") else {
            throw DocsBuild.Failure(message: "The checkout helper is missing. Rebuild Great GUI.")
        }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", helper.path]
        process.environment = DocsBuild.toolEnvironment()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(source.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0, result.hasPrefix("/") else {
            throw DocsBuild.Failure(message: result.isEmpty ? "Could not open the checkout." : result)
        }
        return URL(fileURLWithPath: result, isDirectory: true)
    }
}
