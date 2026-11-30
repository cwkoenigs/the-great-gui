import Foundation
import Observation
import Registry

@Observable final class VercelInfrastructure {
    let folder: URL
    let repository: String
    let gitProject: String
    let projectID: String?
    let detected: Bool
    private let boundHost: Bool
    var host: String
    var scope: String
    var environment = "production"
    var problem: String?

    init(folder: URL, repository: String, gitProject: String) {
        self.folder = folder.resolvingSymlinksInPath().standardizedFileURL
        self.repository = repository
        self.gitProject = gitProject
        let root = self.folder
        func smallFile(_ url: URL) -> Data? {
            guard url.resolvingSymlinksInPath().path == url.path,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, (values.fileSize ?? Int.max) <= 256 * 1024 else { return nil }
            return try? Data(contentsOf: url)
        }
        let link = smallFile(root.appending(path: ".vercel/project.json")).flatMap { data -> ProjectLink? in
            guard let result = try? JSONDecoder().decode(ProjectLink.self, from: data),
                  result.projectId.wholeMatch(of: #/prj_[A-Za-z0-9]+/#) != nil else { return nil }
            return result
        }
        projectID = link?.projectId
        scope = link?.orgId ?? ""
        let inferredHost = link?.projectName.map { $0 + ".vercel.app" } ?? ""
        let directory = root.appending(path: "docs/infra")
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                  options: .skipsHiddenFiles)) ?? []
        let pages = files.compactMap { child -> (String, String?)? in
            let url = directory.appending(path: child.lastPathComponent)
            guard url.pathExtension.lowercased() == "md", url.lastPathComponent.lowercased() != "readme.md",
                  let data = smallFile(url), let text = String(data: data, encoding: .utf8) else { return nil }
            let prefix = "<!-- vercel-deployment: ", suffix = " -->"
            for line in text.components(separatedBy: .newlines) where line.hasPrefix(prefix) && line.hasSuffix(suffix) {
                let hostname = String(line.dropFirst(prefix.count).dropLast(suffix.count))
                return (url.lastPathComponent, hostname)
            }
            return (url.lastPathComponent, nil)
        }
        let bindings = pages.filter { $0.1 != nil }
        let binding = bindings.first { $0.1 == inferredHost } ?? (pages.count == 1 ? pages.first : nil)
        boundHost = binding?.1 != nil
        let readme = smallFile(root.appending(path: "README.md")).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let documented = Set(readme.matches(of: #/(?i)https:\/\/([a-z0-9-]+\.vercel\.app)\b/#).map { String($0.1).lowercased() })
        let documentedHost = documented.count == 1 ? documented.first : nil
        host = binding?.1 ?? (inferredHost.isEmpty ? (documentedHost ?? "") : inferredHost)
        if let filename = binding?.0 {
            environment = String(filename.dropLast(3))
            fileExtension = String(filename.suffix(2))
        }
        detected = link != nil || !bindings.isEmpty || !documented.isEmpty || ["vercel.json", "vercel.ts", ".vercelignore"].contains {
            FileManager.default.fileExists(atPath: root.appending(path: $0).path)
        }
    }

    private struct ProjectLink: Decodable {
        let projectId: String
        let orgId: String
        let projectName: String?
    }
    private var fileExtension = "md"
    var page: String { "docs/infra/" + environment + "." + fileExtension }
    var commandName: String { repository.lowercased() + "-infra-sync" }

    @MainActor func suggestProductionHost() async {
        guard !boundHost, let projectID,
              scope.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9_-]*/#) != nil else { return }
        let previousHost = host, team = scope
        let endpoint = "/v9/projects/" + projectID + "/domains?production=true&limit=100"
        let lookupPath = DocsBuild.toolEnvironment()["PATH"] ?? ""
        let line = ["env", "PATH=" + lookupPath, "vercel", "api", endpoint, "--method", "GET", "--raw", "--scope", team]
            .map(Registry.shellQuote).joined(separator: " ")
        let reply = await Task.detached { ToolRunner.capture(line, timeout: 8) }.value
        guard !Task.isCancelled, host == previousHost, scope == team,
              let listing = try? JSONDecoder().decode(Domains.self, from: Data(reply.utf8)) else { return }
        let hosts = listing.domains.filter { $0.verified && $0.redirect == nil && $0.gitBranch == nil }.map(\.name)
        if !hosts.contains(host), let first = hosts.first { host = first }
    }

    private struct Domains: Decodable {
        struct Domain: Decodable { let name: String; let verified: Bool; let redirect: String?; let gitBranch: String? }
        let domains: [Domain]
    }

    func arguments() throws -> [String] {
        guard host.wholeMatch(of: #/(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z0-9]+/#) != nil else {
            throw DocsBuild.Failure(message: "Enter the production hostname, such as reports.vercel.app.")
        }
        guard !environment.isEmpty, !environment.hasPrefix("."), !environment.contains("/"),
              environment.lowercased() != "readme", !environment.contains(where: { $0.isNewline }),
              !environment.contains("{"), !environment.contains("}") else {
            throw DocsBuild.Failure(message: "Enter an environment filename such as production or development.")
        }
        guard scope.isEmpty || scope.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9_-]*/#) != nil else {
            throw DocsBuild.Failure(message: "Enter a Vercel team slug or ID.")
        }
        var args = [page, host.lowercased(), "--production"]
        if !scope.isEmpty { args += ["--scope", scope] }
        if let projectID { args += ["--project-id", projectID] } else { args += ["--git-project", gitProject] }
        return args
    }

    static func helper() throws -> URL {
        let resources: Bundle?
        if Bundle.main.bundleURL.pathExtension == "app" {
            resources = Bundle.main.url(forResource: "the-great-gui_GreatGUI", withExtension: "bundle").flatMap(Bundle.init(url:))
        } else {
            resources = Bundle.module
        }
        guard let file = resources?.url(forResource: "refresh_vercel_infra", withExtension: "py") else {
            throw DocsBuild.Failure(message: "The app is missing its Vercel refresh helper. Rebuild Great GUI.")
        }
        return file
    }

    static func createPage(helper: URL, arguments: [String], folder: URL) throws {
        let process = Process(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", helper.path] + arguments + ["--setup"]
        process.currentDirectoryURL = folder
        process.environment = DocsBuild.toolEnvironment()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let reason = String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw DocsBuild.Failure(message: reason.isEmpty ? "Could not read the Vercel deployment." : reason)
        }
    }
}

extension AppModel {
    func existingInfraSchedule(for draft: VercelInfrastructure) -> String? {
        guard draft.problem == nil, FileManager.default.fileExists(atPath: draft.folder.appending(path: draft.page).path) else { return nil }
        return registry?.commands.first { command in
            guard command.origin == .personal, command.schedule != nil, let cwd = command.cwd,
                  URL(fileURLWithPath: NSString(string: cwd).expandingTildeInPath).resolvingSymlinksInPath().path == draft.folder.path,
                  agentStatus[command.name]?.loaded == true || isPaused(command.name) else { return false }
            if command.tags.contains("vercel-infra") {
                let binding = [draft.page, draft.host.lowercased(), "--production"].map(Registry.shellQuote).joined(separator: " ")
                return command.run.contains(" " + binding + " ")
            }
            // Earlier personal schedules call the same helper from the Great GUI checkout.
            let words = command.run.components(separatedBy: " ")
            return words.count == 7 && words[0] == "python3" && words[1].hasSuffix("/scripts/refresh_vercel_infra.py")
                && words[2] == draft.page && words[3] == draft.host && words[4] == "--scope" && words[6] == "--production"
        }?.name
    }

    func configureVercel(_ draft: VercelInfrastructure) async throws {
        let folder = draft.folder
        let protected = teamDirectory.resolvingSymlinksInPath().standardizedFileURL
        guard !folder.pathComponents.starts(with: protected.pathComponents) else {
            throw DocsBuild.Failure(message: "Choose a checkout outside the read-only team directory.")
        }
        let helper = try VercelInfrastructure.helper()
        let args = try draft.arguments()
        let run = "python3 -I " + ([helper.path] + args).map(Registry.shellQuote).joined(separator: " ")
        let command = try RegistryWriter.build(name: draft.commandName, run: run,
            desc: "refresh the production deployment in Infra Details", group: "knowledge", cwd: folder.path,
            tags: ["vercel-infra"], schedule: "every 5m")
        let current = try Registry.loadAll(from: registryURL, team: teamURL)
        let existing = current.command(named: command.name)
        if let existing, existing != command {
            throw DocsBuild.Failure(message: "A command named " + command.name + " already exists. Review it in Scheduled or Commands.")
        }
        try await Task.detached { try VercelInfrastructure.createPage(helper: helper, arguments: args, folder: folder) }.value
        if existing == nil { _ = try RegistryWriter.append(command, to: registryURL) }
        reload()
        if let error = loadError { throw error }
        if let error = schedulerNote { throw DocsBuild.Failure(message: "Page saved. " + error.text) }
        guard agentStatus[command.name]?.loaded == true || isPaused(command.name) else {
            throw DocsBuild.Failure(message: "Page saved. Open Scheduled to check why the update job did not load.")
        }
    }
}
