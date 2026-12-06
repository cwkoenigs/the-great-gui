import Foundation
import Observation
import Registry

@MainActor @Observable
final class RepositoryLibrary {
    struct Entry: Decodable, Identifiable {
        let name: String
        let path: String
        let folder: String?
        var id: String { name }
    }
    struct Catalog: Decodable {
        let workspace: String
        var importedFrom: String? = nil
        let entries: [Entry]
        var markdownVersions: [String: String]?
    }
    struct Candidate: Decodable { let folder: String; let name: String; let project: String }
    struct Handoff: Decodable {
        let folder: String
        let branch: String
        let markdown: String?
        struct Check: Decodable {
            let name: String
            let status: String
            let fact: String
        }
        let tests: [Check]?
        let suggestedMarkdown: String?
        let runID: String?
        let draftSource: String?
        let token: String
    }

    func handoff(in name: String, approving text: String? = nil, token: String? = nil, runID: String? = nil) async throws -> Handoff {
        try await reloadCatalog()
        var fields = ["name": name, "readOnlyTeamDirectory": teamDirectory.path]
        fields["runID"] = runID
        fields["markdown"] = text
        fields["token"] = token
        return try await call(text == nil ? "review-handoff" : "approve-handoff", fields: fields)
    }
    struct FAQDraft: Decodable {
        let folder: String
        let branch: String
        let file: String
        let markdown: String
        let token: String
    }

    func faq(_ entry: RecentQuestions.Entry, approved: FAQDraft? = nil) async throws -> FAQDraft {
        guard let path = entry.documentation?.path,
              let source = entry.sources.first(where: { $0.path == path }) else {
            throw DocsBuild.Failure(message: "Recheck the answer to locate its repository source.")
        }
        let parts = path.split(separator: "/")
        guard parts.count == 4, parts[0] == "repositories", parts[1].hasPrefix("repo-"), parts[2] == "docs" else {
            throw DocsBuild.Failure(message: "The suggestion needs a cited repository document.")
        }
        let name = String(parts[1].dropFirst(5))
        let prefix = name + " · "
        guard source.title.hasPrefix(prefix) else { throw DocsBuild.Failure(message: "Unknown source document.") }
        if catalog == nil { try await reloadCatalog() }
        var fields = ["name": name, "question": entry.question, "summary": entry.summary, "sourcePath": path,
                      "readOnlyTeamDirectory": teamDirectory.path,
                      "sourceFile": String(source.title.dropFirst(prefix.count))]
        let sources = entry.sources.compactMap { ref -> [String: String]? in
            guard ref.path.hasPrefix("repositories/repo-" + name + "/docs/"), ref.title.hasPrefix(prefix) else { return nil }
            return ["file": String(ref.title.dropFirst(prefix.count)), "path": ref.path]
        }
        fields["sources"] = String(decoding: try JSONEncoder().encode(sources), as: UTF8.self)
        if let approved { fields["token"] = approved.token }
        return try await call(approved == nil ? "preview-faq" : "approve-faq", fields: fields)
    }
    struct Page: Decodable, Identifiable {
        let file: String
        let root: String
        let title: String
        let kind: String
        var id: String { file }
        var infrastructureEnvironment: String? {
            let parts = title.split(separator: "/")
            guard kind == "Docs", parts.count == 3, parts[0] == "docs", parts[1] == "infra" else { return nil }
            let name = String(parts[2])
            guard name.lowercased().hasSuffix(".md"), name.count > 3,
                  !name.hasPrefix("."), name.lowercased() != "readme.md" else { return nil }
            return String(name.dropLast(3))
        }
    }
    struct Edge: Decodable {
        let from: String
        let to: String
        let what: String
        let declared: Bool
        let mentioned: Bool
        let indexed: Bool
        let count: Int
        let `where`: [String]
    }
    struct Unresolved: Decodable { let repo: String; let uses: String; let what: String }
    struct Detail: Decodable {
        let edges: [Edge]
        let pages: [Page]
        let unresolved: [Unresolved]
        let unavailable: [String]
        let warning: String?
        let captureWarning: String?
    }
    enum Section: String, CaseIterable, Identifiable {
        case docs = "Docs", captures = "Captures", connections = "Connections", terminal = "Terminal"
        var id: Self { self }
    }
    enum Action: String, CaseIterable {
        case capture, decision, flush, changelog, insight, share

        var title: String {
            switch self {
            case .capture: "Capture"
            case .decision: "Record Decision"
            case .flush: "File Drafts in Wiki"
            case .changelog: "Record Changelog Entry"
            case .insight: "Draft Guidance"
            case .share: "Share Drafts for Team Review…"
            }
        }
    }
    private(set) var action: Action?
    private(set) var session: CommandTerminalSession?
    private(set) var sessionResult: String?
    private(set) var closingSession = false
    var catalog: Catalog?
    var detail: Detail?
    var selected = "" {
        didSet {
            if let root = catalog?.workspace, !selected.isEmpty {
                preferences.set(selected, forKey: "lastRepository:" + root)
            }
        }
    }
    var section: Section = .docs { didSet { query = ""; readingFile = nil } }
    var query = ""
    var enteringSource = false
    var source = ""
    var candidate: Candidate?
    var name = ""
    var project = ""
    var busy = false
    var error: String?
    var sheetError: String?
    var reviewVercel = false
    var vercelDetected = false
    var vercelOffer: VercelInfrastructure?
    var vercelMessage: String?
    var pageID = ""
    var readingFile: String?
    @ObservationIgnored var onKnowledgeChanged: (() -> Void)?
    let curationWatch: CurationWatch
    private let preferences: UserDefaults
    private let teamDirectory: URL
    let workspace: ProjectWorkspace
    init(preferences: UserDefaults, workspace: ProjectWorkspace = .init(), teamDirectory: URL = Registry.teamDirectory()) {
        self.workspace = workspace
        curationWatch = CurationWatch(preferences: preferences)
        self.preferences = preferences
        self.teamDirectory = teamDirectory
    }
    func watchID(_ name: String) -> String {
        guard let root = catalog?.workspace else { return "" }
        return URL(fileURLWithPath: root).appending(path: "repos").appending(path: name + ".toml").path
    }

    var listedDraftFiles: Set<String> {
        Set((detail?.pages ?? []).compactMap { page in
            let file = URL(fileURLWithPath: page.file)
            guard page.kind == "Draft", file.deletingLastPathComponent().path == page.root else { return nil }
            return file.lastPathComponent
        })
    }

    var watchedDraftFiles: Set<String>? {
        guard section == .captures else { return nil }
        return curationWatch.status[watchID(selected)]?.files
    }

    func refreshWatchedDrafts() async {
        guard let watchedDraftFiles, detail != nil, watchedDraftFiles != listedDraftFiles else { return }
        await refresh()
    }

    private var mappingKey: String { "repositoryFolders:" + (catalog?.workspace ?? "") }
    private var folders: [String: String] { preferences.dictionary(forKey: mappingKey) as? [String: String] ?? [:] }
    var entry: Entry? { catalog?.entries.first { $0.name == selected } }
    var infrastructurePages: [Page] {
        (detail?.pages ?? []).filter { $0.infrastructureEnvironment != nil }.sorted { $0.title < $1.title }
    }
    func openInfrastructure(_ page: Page) {
        section = .docs
        selectPage(page)
    }
    var pages: [Page] { detail?.pages.filter { ($0.kind == "Docs") == (section == .docs) } ?? [] }
    var visiblePages: [Page] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? pages : pages.filter { $0.title.localizedCaseInsensitiveContains(term) }
    }
    var page: Page? { visiblePages.first { $0.id == pageID } ?? visiblePages.first }
    var readingPage: Page? {
        guard section == .docs, let readingFile else { return nil }
        return pages.first { $0.id == readingFile }
    }

    func selectPage(_ page: Page) {
        pageID = page.id
        if section == .docs { readingFile = page.id }
    }

    private(set) var launchError: String?

    func startCuration(_ action: Action, in repository: String) async {
        guard !busy, session == nil else { return }
        launchError = nil
        if catalog == nil { await refresh() }
        guard catalog?.entries.contains(where: { $0.name == repository && $0.folder != nil }) == true else {
            launchError = "Locate the checkout for " + repository + " in Manage Repositories."
            return
        }
        await select(repository)
        if selected == repository { startCuration(action) }
    }

    func startCuration(_ action: Action) {
        guard !busy, session == nil, let entry, let folder = entry.folder else { return }
        launchError = nil
        self.action = action
        sessionResult = nil
        var environment = workspace.environment()
        environment["DS_WIKI_REPOSITORY"] = entry.name
        environment["DS_WIKI_READ_ONLY_TEAM"] = teamDirectory.path
        let run = AppModel.RunState(name: action.title, run: "ds-next curate " + action.rawValue,
                                    cwd: folder, interactive: true, env: environment)
        session = CommandTerminalSession(run: run, mode: .curation(action, folder: folder)) { [weak self] code in
            guard let self else { return }
            sessionResult = code == 0 ? "Session ended." : "Session stopped. Check the terminal output and your ds-next installation."
            if closingSession { returnToRepository() }
        }
    }

    func closeCuration() {
        guard let session, !closingSession else { return }
        if sessionResult == nil {
            closingSession = true
            session.terminal.terminate()
        } else {
            returnToRepository()
        }
    }

    private func returnToRepository() {
        onKnowledgeChanged?()
        let finished = action
        let previousPages = Set(detail?.pages.map(\.id) ?? [])
        session = nil
        action = nil
        sessionResult = nil
        closingSession = false
        section = (finished == .capture || finished == .flush || finished == .share || finished == .insight) ? .captures : .docs
        let target: String?
        switch finished {
        case .decision: target = "DECISIONS.md"
        case .changelog: target = "CHANGELOG.md"
        default: target = nil
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await reload()
                let preferred = pages.first { $0.title == target } ?? pages.first { !previousPages.contains($0.id) }
                if let preferred { selectPage(preferred) }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func call<T: Decodable>(_ op: String, fields: [String: String] = [:], includeMarkdownVersions: Bool = false) async throws -> T {
        var payload: [String: Any] = fields
        payload["op"] = op
        payload["folders"] = folders
        payload["folderMaps"] = DocsBuild.folderMaps(in: preferences)
        if includeMarkdownVersions {
            payload["includeMarkdownVersions"] = true
        }
        if op != "list", let root = catalog?.workspace { payload["expectedWorkspace"] = root }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let (status, reply) = try await Task.detached { [workspace] in
            try DSNextCommand.run(["repositories"], body: data, deadline: 120, workspace: workspace)
        }.value
        if status != 0 {
            let message = (try? JSONSerialization.jsonObject(with: reply) as? [String: String])?["error"]
            throw DocsBuild.Failure(message: message ?? "Update ds-next to a version with repository browsing support.")
        }
        return try JSONDecoder().decode(T.self, from: reply)
    }

    func refresh() async {
        guard !busy, session == nil else { return }
        busy = true
        defer { busy = false }
        do { try await reload() } catch { self.error = error.localizedDescription }
    }

    private func reload() async throws {
        error = nil
        let previousWorkspace = catalog?.workspace
        let previousEntry = entry
        try await reloadCatalog()
        if let catalog, previousWorkspace != catalog.workspace || entry == nil {
            let last = preferences.string(forKey: "lastRepository:" + catalog.workspace)
            selected = catalog.entries.first { $0.name == last }?.name ?? catalog.entries.first?.name ?? ""
        }
        if catalog?.workspace != previousWorkspace || entry?.id != previousEntry?.id || entry?.folder != previousEntry?.folder { detail = nil }
        try await loadDetail()
    }

    private func reloadCatalog() async throws {
        let previousWorkspace = catalog?.workspace
        catalog = try await call("list")
        if let old = catalog?.importedFrom, let root = catalog?.workspace, old != root, previousWorkspace != root {
            // Foundation and Git may spell the same checkout with different local symlink prefixes.
            let prefs = preferences.dictionaryRepresentation()
            let oldPath = URL(fileURLWithPath: old).resolvingSymlinksInPath().standardizedFileURL.path
            func previousKey(_ prefix: String) -> String? {
                let exact = prefix + old
                if prefs[exact] != nil { return exact }
                return prefs.keys.sorted().first { key in
                    guard key.hasPrefix(prefix) else { return false }
                    let path = String(key.dropFirst(prefix.count))
                    return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path == oldPath
                }
            }
            if let key = previousKey("repositoryFolders:"), let oldMap = prefs[key] as? [String: String] {
                preferences.set(oldMap.merging(folders) { _, new in new }, forKey: mappingKey)
            }
            if prefs["lastRepository:" + root] == nil, let key = previousKey("lastRepository:"), let last = prefs[key] as? String {
                preferences.set(last, forKey: "lastRepository:" + root)
            }
            curationWatch.migrateRegistrations(from: old, to: root)
        }
        if previousWorkspace != catalog?.workspace && (previousWorkspace != nil || !folders.isEmpty) {
            catalog = try await call("list")
        }
    }

    func wikiPages(for name: String?) async throws -> [WikiPage] {
        struct Response: Decodable { let pages: [WikiPage] }
        let reply: Response = try await call("wiki-pages", fields: name.map { ["name": $0] } ?? [:])
        return reply.pages
    }

    func docsCatalog() async throws -> Catalog {
        try await call("list", includeMarkdownVersions: true)
    }

    func refreshDocumentList(ifPublished titles: Set<String>?) async {
        guard section == .docs, let titles, detail != nil, Set(pages.map(\.title)) != titles else { return }
        await refresh()
    }

    func editorURL(for source: DocsChat.Source) async throws -> URL {
        try await reloadCatalog()
        guard let entry = catalog?.entries.first(where: { source.path == "repositories/repo-" + $0.name + "/overview/" }),
              let folder = entry.folder else { throw DocsBuild.Failure(message: "Locate the cited checkout in Manage Repositories.") }
        return try Self.editorURL(for: source, in: URL(fileURLWithPath: folder))
    }

    static func editorURL(for source: DocsChat.Source, in root: URL) throws -> URL {
        let folder = root.resolvingSymlinksInPath().standardizedFileURL
        guard let file = source.file, !file.hasPrefix("/"), !file.split(separator: "/").contains(".."),
              let line = source.line, line > 0 else { throw DocsBuild.Failure(message: "Invalid source location.") }
        let target = folder.appending(path: file).resolvingSymlinksInPath().standardizedFileURL
        guard target.pathComponents.starts(with: folder.pathComponents),
              (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw DocsBuild.Failure(message: "The cited file has moved. Ask again for its current location.")
        }
        var url = URLComponents()
        url.scheme = "vscode"
        url.host = "file"
        url.path = target.path + ":" + String(line)
        guard let link = url.url else { throw DocsBuild.Failure(message: "Invalid source location.") }
        return link
    }

    private func loadDetail() async throws {
        if !selected.isEmpty { detail = try await call("detail", fields: ["name": selected]) }
    }

    func select(_ id: String) async {
        guard !busy, session == nil, id != selected else { return }
        vercelOffer = nil
        vercelMessage = nil
        selected = id
        detail = nil
        query = ""
        pageID = ""
        readingFile = nil
        busy = true
        error = nil
        defer { busy = false }
        do { try await loadDetail() } catch { self.error = error.localizedDescription }
    }

    func beginRegistration() {
        candidate = nil
        source = ""
        sheetError = nil
        enteringSource = true
    }

    func inspectSource() async {
        guard !busy, session == nil else { return }
        let location = source
        busy = true
        defer { busy = false }
        do {
            let directory = try await Task.detached { try InternalApps.repositoryFolder(location) }.value
            try await inspectCandidate(directory)
            enteringSource = false
        } catch { sheetError = error.localizedDescription }
    }

    private func inspectCandidate(_ directory: URL) async throws {
        let draft: Candidate = try await call("inspect", fields: ["folder": directory.path])
        name = catalog?.entries.first(where: { $0.path == draft.project })?.name ?? draft.name
        project = draft.project
        sheetError = nil
        vercelDetected = VercelInfrastructure(folder: directory, repository: name, gitProject: project).detected
        reviewVercel = vercelDetected
        candidate = draft
    }

    func register() async {
        guard !busy, session == nil, let candidate else { return }
        busy = true
        defer { busy = false }
        do {
            let reply: [String: String] = try await call("register", fields: ["name": name, "project": project, "folder": candidate.folder])
            guard let id = reply["name"] else { throw DocsBuild.Failure(message: "Missing registration result.") }
            var mapping = folders
            mapping[id] = candidate.folder
            curationWatch.stopIfMoved(watchID(id), to: candidate.folder)
            preferences.set(mapping, forKey: mappingKey)
            onKnowledgeChanged?()
            selected = id
            vercelOffer = nil
            vercelMessage = nil
            detail = nil
            query = ""
            pageID = ""
            readingFile = nil
            self.candidate = nil
            try await reload()
            if reviewVercel { offerVercel() }
        } catch {
            if self.candidate == nil { self.error = error.localizedDescription } else { sheetError = error.localizedDescription }
        }
    }

    func offerVercel() {
        guard let entry, let folder = entry.folder else { return }
        vercelMessage = nil
        vercelOffer = VercelInfrastructure(folder: URL(fileURLWithPath: folder), repository: entry.name, gitProject: entry.path)
    }

    func acceptVercel(using app: AppModel) async {
        guard !busy, let offer = vercelOffer, entry?.name == offer.repository else { return }
        busy = true
        defer { busy = false }
        offer.problem = nil
        do {
            try await app.configureVercel(offer)
            onKnowledgeChanged?()
            try await reload()
            vercelMessage = offer.page + " · " + offer.commandName + (app.isPaused(offer.commandName) ? " is paused in Scheduled." : " checks every five minutes.")
            vercelOffer = nil
        } catch { offer.problem = error.localizedDescription }
    }
}
