import AppKit
import Darwin
import Foundation
import Observation
import Registry
import Runner

/// The local project wiki and team skills site. The last good build remains available while a new one runs.
@MainActor @Observable
final class DocsLibrary {
    private(set) var building = false
    private(set) var opening = false
    private(set) var builtAt: Date?
    private(set) var url: URL?
    private(set) var revision = 0
    private(set) var note: AppModel.Note?
    let chat: DocsChat
    let recentQuestions: RecentQuestions
    enum Section: String, CaseIterable, Identifiable {
        case reader = "Reader", recent = "Recently Asked"
        var id: Self { self }
    }
    var section: Section = .reader
    private var stale = false
    private var refreshAgain = false
    var showingChat = true
    var questionFocusRequested = false
    private(set) var navigationRevision = 0
    private(set) var currentSource: String?
    private var displayedURL: URL?
    private var sourcePath: String?
    private var sourceFragment: String?
    private var repositoryIndex: DocsBuild.RepositoryIndex?
    private var lastAutomaticBuild: [String: String]?
    private var retryAfter = Date.distantPast

    func repositoryPageURL(in repository: String, file: String) -> URL? {
        guard let route = repositoryIndex?.routes[repository + " · " + file],
              route.hasPrefix("repositories/repo-" + repository + "/docs/") else { return nil }
        return url?.appending(path: route)
    }

    var pageURL: URL? {
        guard let url else { return nil }
        guard let sourcePath else { return url }
        let page = url.appending(path: sourcePath)
        guard let sourceFragment, var target = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return page }
        target.fragment = sourceFragment
        return target.url ?? page
    }

    private let site: URL
    private let cache: URL
    typealias Builder = @Sendable (URL) throws -> Void
    private let makeBuilder: () -> Builder
    private let openURL: (URL) -> Bool
    private var server: DocsServer?

    init(cache: URL = DocsBuild.cacheDirectory(),
         preferences: UserDefaults = .standard, workspace: ProjectWorkspace = .init(),
         rebuild: (@Sendable (URL) throws -> Void)? = nil,
         openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.cache = cache
        site = cache.appendingPathComponent("site", isDirectory: true)
        self.makeBuilder = {
            if let rebuild { return rebuild }
            let maps = DocsBuild.folderMaps(in: preferences)
            return { cache in try DocsBuild.rebuild(in: cache, folderMaps: maps, workspace: workspace) }
        }
        let index = site.appendingPathComponent(".repository-sources.json")
        recentQuestions = RecentQuestions(preferences: preferences, library: cache.standardizedFileURL.path)
        chat = DocsChat(recentQuestions: recentQuestions, preferences: preferences, run: { try DocsChat.request($0, $1, index: index, workspace: workspace) })
        let format = try? String(contentsOf: site.appending(path: ".ds-next-site"), encoding: .utf8)
        stale = rebuild == nil && (!FileManager.default.fileExists(atPath: index.path)
            || format?.components(separatedBy: .newlines).contains("wiki-projects: 1") != true)
        self.openURL = openURL
        builtAt = Self.buildDate(site)
        if rebuild == nil, let update = InternalApps.installed().updatedAt,
           update > (builtAt ?? .distantPast).timeIntervalSince1970 { stale = true }
    }

    func askDocs() {
        showingChat = true
        questionFocusRequested = true
    }

    /// A reader owns this task. SwiftUI cancels it on exit and rechecks on return.
    func watchReader(catalog: () async throws -> RepositoryLibrary.Catalog, interval: Duration = .seconds(6)) async {
        openReader()
        while !Task.isCancelled {
            await reconcileReader(catalog: catalog)
            do { try await Task.sleep(for: interval) } catch { return }
        }
    }

    func reconcileReader(catalog: () async throws -> RepositoryLibrary.Catalog) async {
        guard !building else { return }
        let generation = revision
        guard let current = try? await catalog(), !Task.isCancelled else { return }
        let index = await loadRepositoryIndex()
        guard !Task.isCancelled, revision == generation, !building else { return }
        let names = Set(current.entries.map(\.name))
        if names == index.names && (current.markdownVersions == nil || current.markdownVersions == index.markdownVersions) {
            lastAutomaticBuild = nil
            return
        }
        // Older ds-next installations still support automatic registry reconciliation.
        let version = current.markdownVersions ?? Dictionary(uniqueKeysWithValues: names.map { ($0, "") })
        guard version != lastAutomaticBuild || Date() >= retryAfter else { return }
        lastAutomaticBuild = version
        retryAfter = Date().addingTimeInterval(60)
        refresh()
    }

    func publishedFiles(in repository: String) -> Set<String>? {
        guard let index = repositoryIndex, index.names.contains(repository) else { return nil }
        let prefix = repository + " · "
        return Set(index.routes.keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil })
    }

    @discardableResult
    private func loadRepositoryIndex() async -> DocsBuild.RepositoryIndex {
        if let repositoryIndex { return repositoryIndex }
        let site = self.site
        let index = await Task.detached { DocsBuild.RepositoryIndex(site: site) }.value
        if let repositoryIndex { return repositoryIndex }
        repositoryIndex = index
        return index
    }

    func openReader() {
        guard !opening else { return }
        if builtAt == nil || stale {
            build(openAfter: true)
            return
        }
        guard url == nil else { return }
        opening = true
        Task {
            defer { opening = false }
            do {
                await loadRepositoryIndex()
                let listener = try DocsServer(site: site)
                url = try await listener.start()
                server = listener
            } catch {
                note = .init(ok: false, text: "Could not serve the docs", fix: error.localizedDescription)
            }
        }
    }

    func openSource(_ path: String, fragment: String? = nil) {
        guard Self.isSourcePath(path) else { return }
        section = .reader
        sourcePath = path
        sourceFragment = fragment
        navigationRevision += 1
        openReader()
    }

    func openCitation(_ source: DocsChat.Source, repositories: RepositoryLibrary) async {
        guard source.file != nil else {
            openSource(source.path, fragment: source.fragment)
            return
        }
        do {
            let target = try await repositories.editorURL(for: source)
            guard openURL(target) else { throw DocsBuild.Failure(message: "Open VS Code to view " + source.title) }
        } catch {
            chat.reportError(error.localizedDescription, title: "Could not open code citation")
        }
    }

    func observePage(_ page: URL?) {
        guard let url, let page, page.scheme == url.scheme, page.host == url.host, page.port == url.port else {
            displayedURL = nil
            currentSource = nil
            return
        }
        displayedURL = page
        let path = page.path(percentEncoded: true).trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
        currentSource = Self.isSourcePath(path) ? path : nil
    }

    var currentRepository: String? {
        guard let currentSource, currentSource.hasPrefix("repositories/repo-") else { return nil }
        return currentSource.split(separator: "/").dropFirst().first.map { String($0.dropFirst("repo-".count)) }
    }

    func repositoryChanged() {
        stale = true
        if building { refreshAgain = true }
        else if url != nil { refresh() }
    }

    nonisolated fileprivate static func isSourcePath(_ path: String) -> Bool {
        path.range(of: #"^(?:(?:standards|skills)/[a-z0-9][a-z0-9._-]*|repositories/repo-[A-Za-z0-9_-][A-Za-z0-9._-]*/(?:overview|(?:docs|captures)/page-[a-z0-9-]+))/$"#, options: .regularExpression) != nil
    }

    func openInBrowser() {
        guard let url = displayedURL ?? pageURL, !openURL(url) else { return }
        note = .init(ok: false, text: "Could not open the browser", fix: "Open \(url.absoluteString) in your browser.")
    }

    func refresh() {
        build(openAfter: url == nil)
    }

    private func build(openAfter: Bool) {
        guard !building else { return }
        building = true
        note = nil
        let buildSite = makeBuilder()
        let cache = self.cache
        let site = self.site
        Task {
            do {
                repositoryIndex = try await Task.detached(priority: .userInitiated) {
                    try buildSite(cache)
                    return DocsBuild.RepositoryIndex(site: site)
                }.value
                builtAt = Self.buildDate(site)
                stale = false
                revision += 1
                note = .init(ok: true, text: "Knowledge base is up to date")
            } catch {
                note = .init(ok: false, text: "Could not build the docs", fix: error.localizedDescription)
            }
            building = false
            if refreshAgain {
                refreshAgain = false
                build(openAfter: openAfter)
            } else if openAfter, note?.ok == true { openReader() }
        }
    }

    private static func buildDate(_ site: URL) -> Date? {
        let index = site.appendingPathComponent("index.html")
        return try? index.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}

enum DocsBuild {
    struct RepositoryIndex {
        var names: Set<String> = []
        var routes: [String: String] = [:]
        let markdownVersions: [String: String]?

        // ds-next publishes [route, source title, Markdown] rows. Even an unavailable
        // checkout gets an overview, so membership is independent of its document count.
        init(site: URL) {
            markdownVersions = (try? Data(contentsOf: site.appending(path: ".repository-markdown-versions.json")))
                .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
            guard let data = try? Data(contentsOf: site.appending(path: ".repository-sources.json")),
                  let rows = try? JSONDecoder().decode([[String]].self, from: data) else { return }
            for row in rows where row.count >= 2 && row[0].hasPrefix("repositories/repo-") {
                let path = row[0] + "/"
                guard DocsLibrary.isSourcePath(path) else { continue }
                if path.hasSuffix("/overview/") {
                    names.insert(row[1])
                } else if path.contains("/docs/") {
                    routes[row[1]] = path
                }
            }
        }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func folderMaps(in preferences: UserDefaults) -> [String: [String: String]] {
        preferences.dictionaryRepresentation().reduce(into: [:]) { result, item in
            if item.key.hasPrefix("repositoryFolders:"), let folders = item.value as? [String: String] {
                result[String(item.key.dropFirst("repositoryFolders:".count))] = folders
            }
        }
    }

    static func cacheDirectory(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let path = environment["GREAT_GUI_DOCS_CACHE"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return URL.cachesDirectory.appendingPathComponent("com.cwkoenigs.the-great-gui/Docs", isDirectory: true)
    }

    static func toolEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let userBin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        environment["PATH"] = [environment["PATH"], userBin, "/opt/homebrew/bin", "/usr/local/bin"]
            .compactMap { $0 }.joined(separator: ":")
        InternalApps.installed().apply(to: &environment)
        return environment
    }

    /// Build outside any project, then publish the complete site without replacing a good build on failure.
    static func rebuild(in cache: URL, command: String = "exec ds-next docs --out", folderMaps: [String: [String: String]] = [:], workspace: ProjectWorkspace = .init()) throws {
        let fm = FileManager.default
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: attributes)
        let candidate = cache.appendingPathComponent("build-\(UUID().uuidString)", isDirectory: true)
        let staging = fm.temporaryDirectory.appendingPathComponent("great-gui-docs-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: attributes)
        defer {
            try? fm.removeItem(at: staging)
            try? fm.removeItem(at: candidate)
        }

        let log = staging.appendingPathComponent("build.log")
        try Data().write(to: log)
        let output = try FileHandle(forUpdating: log)
        defer { try? output.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ProcessRun.defaultShell())
        process.arguments = ["-lc", InternalApps.installed().loginCommand(command + " " + Registry.shellQuote(candidate.path))]
        process.currentDirectoryURL = staging
        var environment = workspace.environment()
        environment["DS_DOCS_REPOSITORY_FOLDERS"] = String(decoding: try JSONEncoder().encode(folderMaps), as: UTF8.self)
        environment["TMPDIR"] = staging.path
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let end = try output.seekToEnd()
            try output.seek(toOffset: end > 4096 ? end - 4096 : 0)
            let tail = Ansi.strip(String(decoding: try output.readToEnd() ?? Data(), as: UTF8.self))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let fix = process.terminationStatus == 127
                ? "Install ds-next and make it available on PATH."
                : (tail.isEmpty ? "ds-next exited with code \(process.terminationStatus)." : tail)
            throw Failure(message: fix)
        }
        guard fm.fileExists(atPath: candidate.appendingPathComponent("index.html").path) else {
            throw Failure(message: "ds-next did not produce an index.html.")
        }

        if command == "exec ds-next docs --out", !fm.fileExists(atPath: candidate.appendingPathComponent(".repository-sources.json").path) {
            throw Failure(message: "Update ds-next to include registered repositories in the docs build.")
        }
        let site = cache.appendingPathComponent("site", isDirectory: true)
        if !fm.fileExists(atPath: site.path) {
            do {
                try fm.moveItem(at: candidate, to: site)
                return
            } catch {
                guard fm.fileExists(atPath: site.path) else { throw error }
            }
        }
        // The listener can keep reading the same path while the two directories are exchanged.
        guard renameatx_np(AT_FDCWD, candidate.path, AT_FDCWD, site.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure(message: "Could not replace the cached docs: \(String(cString: strerror(errno))).")
        }
    }
}
