import Foundation
import Observation

@Observable @MainActor
final class WikiLibrary {
    enum Tab: String, CaseIterable, Identifiable {
        case pages = "Pages", sources = "Sources", graph = "Graph", ask = "Ask", review = "Review", revisions = "Revisions"
        var id: Self { self }
    }
    enum File: String, CaseIterable, Identifiable {
        case index = "index.md", log = "log.md", schema = "SCHEMA.md"
        var id: Self { self }
        var path: String { self == .schema ? rawValue : "wiki/" + rawValue }
        static func linked(_ target: String) -> Self? {
            allCases.first { file in
                file.rawValue.caseInsensitiveCompare(target) == .orderedSame
                    || file.path.caseInsensitiveCompare(target) == .orderedSame
                    || (file != .schema && file.rawValue.caseInsensitiveCompare(target + ".md") == .orderedSame)
            }
        }
    }
    private enum Item {
        case page(String), file(File)
    }
    let vault: WikiVault
    let assistant = WikiConversation()
    var tab = Tab.pages
    private(set) var state: WikiSnapshot?
    var readProject: ((String?) async throws -> [WikiPage])?
    private var projectPages: [WikiPage] = []
    private(set) var mountedProject: String?
    private(set) var showingProjectLibrary = false
    var search = ""
    private var item: Item?
    private var diskIndex = ""
    var selection: String? {
        if case .page(let title) = item { return title }
        return nil
    }
    var selectedFile: File? {
        if case .file(let file) = item { return file }
        return nil
    }
    var editing = false
    var newPage = false
    var title = ""
    var draft = ""
    private var editBase: WikiSnapshot?
    var selectedSource: String?
    private(set) var sourcePreview = ""
    private(set) var takeaways = ""
    var guidance = ""
    var answerFormat = WikiAssistant.AnswerFormat.prose
    private(set) var answeredFormat = WikiAssistant.AnswerFormat.prose
    var question = ""
    var answer = ""
    private(set) var answeredQuestion = ""
    var report = ""
    private(set) var reviewTask: Task<Void, Never>?
    var status = ""
    var error = ""
    var busy = false
    var revisionMessage = ""
    private(set) var revisions = ""
    var schemaRequest = ""
    var schemaDraft: String?
    var hasDraft: Bool { editing || schemaDraft != nil }
    private var schemaBase: String?
    var modelStatus: String? { WikiAssistant.unavailableReason }

    init(root: URL) { vault = WikiVault(root: root) }
    var selectedPage: WikiPage? { selection.flatMap { state?.page($0) } }
    var matches: [WikiPage] { state?.search(search) ?? [] }
    var matchingFiles: [File] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return File.allCases.filter { text.isEmpty || $0.path.localizedCaseInsensitiveContains(text) }
    }

    func contents(of file: File) -> String {
        switch file {
        case .index: diskIndex
        case .log: state?.log ?? ""
        case .schema: state?.schema ?? ""
        }
    }

    func openFile(_ file: File) {
        guard !hasDraft else { return }
        item = .file(file)
        tab = .pages
    }

    func openSearchResult() {
        if !search.isEmpty, let first = matchingFiles.first { openFile(first) }
        else if let page = matches.first { open(page.title) }
    }

    func reload() {
        do {
            var snapshot = try vault.load()
            diskIndex = snapshot.index
            snapshot.pages += projectPages
            if !projectPages.isEmpty {
                snapshot.index += "\n" + WikiCatalog.markdown(projectPages).components(separatedBy: "\n").dropFirst().joined(separator: "\n")
            }
            state = snapshot
            if selectedPage == nil && selectedFile == nil && !editing {
                item = snapshot.pages.first.map { .page($0.title) } ?? .file(.index)
            }
        } catch { self.error = error.localizedDescription }
    }
    func mountProject(_ name: String?, target: String? = nil) async {
        guard !busy, !hasDraft, let readProject else { return }
        await perform("Reading project wiki…") {
            let pages = try await readProject(name)
            let next = target ?? pages.first(where: {
                name == nil ? $0.title.hasPrefix("Guidance / ") : ($0.project == name && $0.title.components(separatedBy: " / ").count == 2)
            })?.title
            projectPages = pages
            mountedProject = name
            showingProjectLibrary = true
            search = ""
            tab = .pages
            item = next.map(Item.page)
            reload()
            if let target, state?.page(target) == nil { throw WikiError("This project page is unavailable. Check its checkout in Repositories.") }
            status = pages.isEmpty ? "No project guidance is available yet." : ""
        }
    }
    func refreshProjectPages() async {
        guard showingProjectLibrary, !editing, !busy, let readProject else { return }
        let name = mountedProject
        do {
            let pages = try await readProject(name)
            try Task.checkCancellation()
            guard showingProjectLibrary, mountedProject == name, !busy, !editing else { return }
            projectPages = pages
            reload()
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func unmountProject() {
        guard !busy, !editing else { return }
        projectPages = []
        mountedProject = nil
        showingProjectLibrary = false
        search = ""
        status = ""
        reload()
    }
    // External editors may save by replacing a file or by writing in place. Refresh only while
    // the screen is active and leave the editable draft anchored to its original version.
    func observeFiles() async {
        var previous: [WikiVault.FileStamp]?
        let vault = self.vault
        while !Task.isCancelled {
            do {
                let current = try await Task.detached(priority: .utility) { try vault.stamps() }.value
                try Task.checkCancellation()
                if previous != current { reload(); previous = current }
                try await Task.sleep(for: .seconds(4))
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription; return }
        }
    }
    func open(_ page: String) {
        guard !hasDraft else { return }
        if let existing = state?.page(page) {
            item = .page(existing.title)
            tab = .pages
        } else if let file = File.linked(page) {
            openFile(file)
        } else if page.hasPrefix("Project / ") || page.hasPrefix("Guidance / ") {
            let parts = page.components(separatedBy: " / ")
            let project = parts.first == "Project" ? parts[1].removingPercentEncoding : nil
            Task { await mountProject(project, target: page) }
        } else { startNew(page) }
    }
    func startNew(_ named: String = "", body: String = "") {
        guard !hasDraft, !busy, let state else { return }
        tab = .pages
        editBase = state
        draft = body
        title = named
        newPage = true
        editing = true
        error = ""
    }
    func edit() {
        guard !busy, let state, let page = selectedPage, page.project == nil else { return }
        editBase = state
        draft = page.body
        title = page.title
        newPage = false
        editing = true
        error = ""
    }
    func save() {
        guard let base = editBase else { return }
        do {
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !newPage || base.page(name) == nil else { throw WikiError("A page with this title already exists.") }
            try vault.commit([WikiPage(title: name, body: draft)], basedOn: base, operation: newPage ? "create" : "edit", detail: name)
            item = .page(name)
            editing = false
            editBase = nil
            search = ""
            error = ""
            reload()
        } catch { self.error = error.localizedDescription }
    }
    func cancelEdit() { editing = false; editBase = nil; error = ""; reload() }
    func importFile(_ url: URL, attachment: Bool = false) async {
        guard !busy else { return }
        let vault = self.vault
        var imported: String?
        await perform("Importing source…") {
            imported = try await Task.detached(priority: .userInitiated) { try vault.importSource(url, attachment: attachment) }.value
            reload()
        }
        if let imported {
            if attachment {
                if let selectedSource { await selectSource(selectedSource) }
                status = "Stored raw/assets/" + imported
            } else { await selectSource(imported) }
        }
    }
    func selectSource(_ name: String) async {
        guard !busy else { return }
        selectedSource = name
        takeaways = ""
        guidance = ""
        sourcePreview = ""
        let vault = self.vault
        await perform("Reading source…") {
            sourcePreview = try await Task.detached(priority: .userInitiated) {
                try vault.sourceText(name)
            }.value
            status = ""
        }
    }
    func discuss() async {
        guard !busy, let state, !sourcePreview.isEmpty else { return }
        let feedback = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard feedback.count <= 1000 else { error = "Keep your feedback within 1,000 characters."; return }
        await perform("Reviewing source takeaways…") {
            takeaways = try await WikiAssistant.takeaways(text: sourcePreview, previous: takeaways, guidance: feedback, schema: state.schema)
            guidance = ""
            status = ""
        }
    }
    func ingest() async {
        guard !busy, !editing, let state, let name = selectedSource, !takeaways.isEmpty,
              guidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        await perform("Integrating \(name)…") {
            let vault = self.vault
            let original = sourcePreview
            let edits = try await WikiAssistant.ingest(name: name, text: original, takeaways: takeaways, state: state)
            try await Task.detached {
                try vault.commit(edits, basedOn: state, operation: "ingest",
                                 detail: name + " · " + edits.map { "[[\($0.title)]]" }.joined(separator: ", "),
                                 reviewedSource: (name, original))
            }.value
            reload()
            if let page = edits.first { open(page.title) }
            status = "Ingested \(name) into \(edits.count) pages."
        }
    }
    func ask() async {
        let input = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !input.isEmpty, let state else { return }
        guard input.count <= 1000 else { error = "Keep your question under 1,001 characters for the on-device model."; return }
        let format = answerFormat
        await perform("Reading the index and cited pages…") {
            let result = try await WikiAssistant.answer(input, state: state, format: format)
            try vault.commit([], basedOn: state, operation: "query", detail: input)
            answer = result
            answeredQuestion = input
            answeredFormat = format
            reload()
            status = ""
        }
    }
    func fileAnswer() {
        guard !answer.isEmpty else { return }
        let name = answeredQuestion.components(separatedBy: CharacterSet(charactersIn: "/:\\[]|#?").union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let suggested = String(name.prefix(80)).trimmingCharacters(in: .whitespaces)
        let body: String
        if answeredFormat == .slides, answer.hasPrefix("---\nmarp: true\n") {
            body = answer.replacingOccurrences(of: "---\nmarp: true\n", with: "---\nwiki-kind: Analyses\nmarp: true\n", options: .anchored)
        } else {
            body = WikiPage.metadata(answeredFormat.kind) + "# " + answeredQuestion + "\n\n" + answer
        }
        startNew(suggested, body: body)
    }
    func startReview() {
        guard !busy, reviewTask == nil else { return }
        reviewTask = Task {
            defer { reviewTask = nil }
            await review()
        }
    }
    func review() async {
        guard !busy, let state else { return }
        await perform("Checking the wiki…") {
            let result = try await WikiAssistant.review(state) { self.status = $0 }
            try Task.checkCancellation()
            try vault.commit([], basedOn: state, operation: "lint", detail: "Reviewed \(state.pages.count) pages")
            report = result
            reload()
            status = ""
        }
    }
    func readRevisions(save: Bool = false) async {
        guard !busy else { return }
        let vault = self.vault
        let message = save ? revisionMessage.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        await perform(save ? "Saving local revision…" : "Reading local revisions…") {
            revisions = try await Task.detached { try vault.revisions(saving: message) }.value
            if save { revisionMessage = "" }
            status = ""
        }
    }
    func editSchema() {
        schemaRequest = ""
        schemaBase = state?.schema
        schemaDraft = schemaBase
    }
    func suggestSchema() async {
        guard !busy, let schemaDraft else { return }
        let request = schemaRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, request.count <= 1000 else { error = "Describe the change in up to 1,000 characters."; return }
        await perform("Revising the conventions…") {
            self.schemaDraft = try await WikiAssistant.reviseSchema(schemaDraft, request: request)
            self.schemaRequest = ""
            status = ""
        }
    }
    func saveSchema() {
        guard let schemaDraft, let schemaBase else { return }
        do {
            try vault.saveSchema(schemaDraft, previous: schemaBase)
            self.schemaDraft = nil
            error = ""
            reload()
        } catch { self.error = error.localizedDescription }
    }
    private func perform(_ message: String, work: () async throws -> Void) async {
        busy = true
        status = message
        error = ""
        defer { busy = false }
        do { try await work() }
        catch is CancellationError { status = "Review cancelled." }
        catch { self.error = error.localizedDescription; status = "" }
    }
}
