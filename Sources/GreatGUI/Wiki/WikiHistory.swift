import Foundation

/// A local Git repository of the vault's sources, schema and wiki. An independent index keeps
/// saving a revision separate from any checkout, registry, project repository or user staging area.
struct WikiHistory {
    let root: URL
    private var repository: URL { root.appending(path: ".history.git", directoryHint: .isDirectory) }

    func log() throws -> String {
        guard FileManager.default.fileExists(atPath: repository.path) else { return "No revisions saved." }
        return try git(["log", "--format=%h  %ad  %s", "--date=short", "refs/heads/wiki"])
    }

    func save(files: [URL], message: String) throws {
        if !FileManager.default.fileExists(atPath: repository.path) {
            _ = try git(["init", "--bare", "--template=", "--initial-branch=wiki", repository.path], initializing: true)
        }
        let index = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: index) }
        _ = try git(["read-tree", "--empty"], index: index)
        for start in stride(from: 0, to: files.count, by: 32) {
            let group = files[start..<min(files.count, start + 32)]
            let base = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            let names = try group.map { file in
                let components = file.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                guard components.starts(with: base) else { throw WikiError("The revision contains a file outside the vault.") }
                return components.dropFirst(base.count).joined(separator: "/")
            }
            let hashes = try git(["hash-object", "-w", "--no-filters", "--"] + names).split(separator: "\n")
            guard hashes.count == names.count else { throw WikiError("Git could not store all of this revision.") }
            let entries = zip(hashes, names).map { "100644 " + $0.0 + "\t" + $0.1 + "\0" }.joined()
            _ = try git(["update-index", "-z", "--index-info"], index: index, input: Data(entries.utf8))
        }
        let tree = try git(["write-tree"], index: index)
        let ref = "refs/heads/wiki"
        let parents = try git(["for-each-ref", "--format=%(objectname) %(tree)", ref]).split(separator: " ").map(String.init)
        if parents.count == 2 && parents[1] == tree { return }
        let parent = parents.first
        let commit = try git(["commit-tree", tree] + (parent.map { ["-p", $0] } ?? []) + ["-m", message])
        _ = try git(["update-ref", ref, commit, parent ?? String(repeating: "0", count: tree.count)])
    }

    private func git(_ args: [String], index: URL? = nil, input: Data? = nil, initializing: Bool = false) throws -> String {
        let process = Process()
        process.currentDirectoryURL = root
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1",
                               "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0",
                               "GIT_AUTHOR_NAME": "Local wiki", "GIT_AUTHOR_EMAIL": "wiki@localhost",
                               "GIT_COMMITTER_NAME": "Local wiki", "GIT_COMMITTER_EMAIL": "wiki@localhost"]
        if let index { process.environment?["GIT_INDEX_FILE"] = index.path }
        process.arguments = ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "commit.gpgSign=false",
                             "-c", "gc.auto=0"] + (initializing ? [] : ["--git-dir=" + repository.path, "--work-tree=" + root.path]) + args
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let writer = Pipe()
        process.standardInput = writer
        try process.run()
        if let input { try writer.fileHandleForWriting.write(contentsOf: input) }
        try writer.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else { throw WikiError("Local Git revision failed. " + value) }
        return value
    }
}
