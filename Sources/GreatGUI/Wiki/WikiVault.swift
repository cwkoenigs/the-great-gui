import Darwin
import Foundation

struct WikiError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct WikiPage: Equatable, Identifiable, Decodable {
    let title: String
    var body: String
    var project: String? = nil
    var id: String { title }
    enum Kind: String, CaseIterable {
        case overview = "Overviews", entity = "Entities", concept = "Concepts", source = "Sources"
        case analysis = "Analyses", comparison = "Comparisons", note = "Notes", project = "Project documents"
    }

    /// Generated pages carry a single YAML field. Keep arbitrary frontmatter intact in the editor.
    var frontmatter: String {
        guard body.hasPrefix("---\n"), let end = body.range(of: "\n---\n", range: body.index(body.startIndex, offsetBy: 3)..<body.endIndex)
        else { return "" }
        return String(body[..<end.upperBound])
    }
    var content: String { String(body.dropFirst(frontmatter.count)) }
    var kind: Kind {
        if project != nil { return .project }
        if let field = frontmatter.components(separatedBy: "\n").first(where: { $0.hasPrefix("wiki-kind: ") }),
           let kind = Kind(rawValue: String(field.dropFirst("wiki-kind: ".count))) { return kind }
        if title.caseInsensitiveCompare("Overview") == .orderedSame { return .overview }
        if title.lowercased().hasPrefix("source - ") { return .source }
        if links.contains(where: { $0.lowercased().hasPrefix("source - ") }) { return .concept }
        return .note
    }
    static func metadata(_ kind: Kind) -> String { "---\nwiki-kind: " + kind.rawValue + "\n---\n" }
    var links: [String] { WikiLinks.targets(in: content) }
    var summary: String {
        let line = content.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("<!--") }
        return String((line ?? title).prefix(220))
    }
}

enum WikiLinks {
    struct Link { let range: Range<String.Index>; let target: String; let label: String }
    private static let pattern = try! NSRegularExpression(pattern: #"(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)|(?<!\\)\[\[([^\[\]\n]+)\]\]"#)
    static func inLine(_ line: String) -> [Link] {
        pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap {
            guard let range = Range($0.range, in: line), let inner = Range($0.range(at: 2), in: line) else { return nil }
            let parts = line[inner].components(separatedBy: "|")
            let title = parts[0].components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { return nil }
            return Link(range: range, target: title, label: parts.count > 1 ? parts[1] : String(line[inner]))
        }
    }

    static func targets(in text: String) -> [String] {
        var fence: String?
        var seen = Set<String>()
        var titles: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = ["```", "~~~"].first(where: { trimmed.hasPrefix($0) }) {
                if fence == marker { fence = nil } else if fence == nil { fence = marker }
                continue
            }
            guard fence == nil else { continue }
            for link in inLine(line) where seen.insert(link.target.lowercased()).inserted { titles.append(link.target) }
        }
        return titles
    }
}

struct WikiSnapshot: Equatable {
    var pages: [WikiPage]
    var sources: [String]
    var schema: String
    var index: String
    var log: String

    func page(_ title: String) -> WikiPage? { pages.first { $0.title.caseInsensitiveCompare(title) == .orderedSame } }
    func backlinks(to title: String) -> [WikiPage] {
        pages.filter { $0.title != title && $0.links.contains { $0.caseInsensitiveCompare(title) == .orderedSame } }
    }
    func search(_ query: String) -> [WikiPage] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return pages }
        return pages.filter { page in
            let haystack = page.title + "\n" + page.body
            return words.allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
        }
    }
}

/// The wiki owns a dedicated local directory. Only validated single-component names reach the disk.
struct WikiVault {
    static var defaultRoot: URL {
        if let path = ProcessInfo.processInfo.environment["GREAT_GUI_WIKI_ROOT"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("the-great-gui/Notes", isDirectory: true)
    }
    let root: URL
    private let fm = FileManager.default
    private var pagesFolder: URL { root.appendingPathComponent("wiki", isDirectory: true) }
    private var raw: URL { root.appendingPathComponent("raw", isDirectory: true) }
    private var assets: URL { raw.appendingPathComponent("assets", isDirectory: true) }
    private var schemaURL: URL { root.appendingPathComponent("SCHEMA.md") }
    private var journal: URL { root.appendingPathComponent(".pending.json") }

    static let initialSchema = """
    # Wiki conventions

    Preserve original sources in raw/. Store each wiki page as a UTF-8 Markdown file in wiki/.
    Use the filename without its extension for [[links]]. Reuse existing topic and entity names.
    Cite the source for each factual addition. Distinguish reported facts, interpretations and uncertainties.
    Review the takeaways with the reader before filing. Integrate new evidence into entity and concept
    pages and the overview. Retain citations to earlier evidence and distinguish corrections from unresolved disagreements.
    Consult the categorized index before opening pages to answer a question. Cite each finding.
    State when evidence is insufficient. File useful comparisons and analyses as linked pages.
    During review, flag conflicting claims, missing connections, stale conclusions and questions worth pursuing.
    Include each page in its index.md category with a one-line summary. log.md records dated ingest,
    query and lint operations. Generated pages use wiki-kind frontmatter. Keep Markdown originals and
    referenced images in raw/ and raw/assets/. Preserve handwritten text outside managed synthesis.
    """

    private static let legacySchema = """
    # Wiki conventions

    Preserve original sources in raw/. Store each wiki page as a UTF-8 Markdown file in wiki/.
    Use the filename without its extension for [[links]]. Reuse existing topic and entity names.
    Cite the source for each factual addition. Distinguish reported facts, interpretations and uncertainties.
    On ingest, summarize the source, connect its concepts, and record changes to earlier claims.
    Answer questions from wiki pages with citations. State when the evidence is insufficient.
    During review, flag conflicting claims, missing connections, stale conclusions and questions worth pursuing.
    index.md catalogs the pages. log.md records changes and queries chronologically.
    """

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !name.hasPrefix(".") && name.utf8.count <= 220 &&
        name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\[]|#").union(.controlCharacters)) == nil
    }
    static func validTitle(_ title: String) -> Bool {
        validName(title) && !["index", "log"].contains(title.lowercased())
    }

    private func checkEntry(_ url: URL, directory: Bool) throws {
        try Self.requireLocal(url)
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey])
        guard values.isSymbolicLink != true, directory ? values.isDirectory == true : values.isRegularFile == true else {
            throw WikiError("Expected a local \(directory ? "folder" : "file") at \(url.lastPathComponent).")
        }
    }
    // lstat also detects dangling symlinks, which fileExists(atPath:) follows.
    private func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func ensureDirectory(_ url: URL) throws {
        if !(try exists(url)) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try checkEntry(url, directory: true)
    }

    private func read(_ url: URL) throws -> String? {
        guard try exists(url) else { return nil }
        try checkEntry(url, directory: false)
        return try String(contentsOf: url, encoding: .utf8)
    }
    private func locked<T>(_ work: () throws -> T) throws -> T {
        var ancestor = root.standardizedFileURL
        while !fm.fileExists(atPath: ancestor.path) && ancestor.path != "/" { ancestor.deleteLastPathComponent() }
        try Self.requireLocal(ancestor)
        try ensureDirectory(root)
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw WikiError("Could not open the notes folder.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw WikiError("Could not lock the notes folder.") }
        try ensureDirectory(pagesFolder)
        try ensureDirectory(raw)
        let schema = try read(schemaURL)
        if schema == nil { try Data(Self.initialSchema.utf8).write(to: schemaURL, options: .withoutOverwriting) }
        else if schema == Self.legacySchema { try Self.initialSchema.write(to: schemaURL, atomically: true, encoding: .utf8) }
        try recover()
        return try work()
    }
    private func files(in folder: URL) throws -> [URL] {
        try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    private func sourceFiles() throws -> [URL] {
        try files(in: raw).filter { file in
            if file.lastPathComponent == "assets" { try checkEntry(file, directory: true); return false }
            return true
        }
    }
    private func attachments() throws -> [URL] {
        guard try exists(assets) else { return [] }
        try checkEntry(assets, directory: true)
        return try files(in: assets)
    }
    private func snapshot() throws -> WikiSnapshot {
        var pages: [WikiPage] = []
        for url in try files(in: pagesFolder) where url.pathExtension.lowercased() == "md" {
            let title = url.deletingPathExtension().lastPathComponent
            if ["index", "log"].contains(title.lowercased()) { continue }
            guard Self.validTitle(title), let body = try read(url), !pages.contains(where: {
                $0.title.caseInsensitiveCompare(title) == .orderedSame
            }) else { throw WikiError("Choose a unique wiki page name for \(url.lastPathComponent).") }
            pages.append(WikiPage(title: title, body: body))
        }
        let sources = try sourceFiles().map { url -> String in
            try checkEntry(url, directory: false)
            return url.lastPathComponent
        }
        return try WikiSnapshot(pages: pages, sources: sources, schema: read(schemaURL) ?? "",
                                index: read(pageURL("index")) ?? "", log: read(pageURL("log")) ?? "")
    }
    private func pageURL(_ title: String) throws -> URL {
        let filename = title + ".md"
        let canonical = pagesFolder.appendingPathComponent(filename)
        if try exists(canonical) { return canonical }
        // External editors can create .MD files, including on case-sensitive volumes.
        return try files(in: pagesFolder).first { $0.lastPathComponent.caseInsensitiveCompare(filename) == .orderedSame } ?? canonical
    }
    /// Stat local entries while the screen is visible. Read Markdown only when something changes.
    struct FileStamp: Equatable {
        let path: String
        let date: Date?
        let size: Int?
    }
    func stamps() throws -> [FileStamp] {
        let entries = try files(in: pagesFolder) + sourceFiles() + attachments() + [schemaURL]
        return try entries.map { file in
            let info = try file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return FileStamp(path: file.path, date: info.contentModificationDate, size: info.fileSize)
        }
    }

    func load() throws -> WikiSnapshot {
        try locked {
            var state = try snapshot()
            let index = WikiCatalog.markdown(state.pages)
            if index != state.index {
                try index.write(to: pageURL("index"), atomically: true, encoding: .utf8)
                state.index = index
            }
            if try !exists(pageURL("log")) {
                state.log = "# Activity\n"
                try state.log.write(to: pageURL("log"), atomically: true, encoding: .utf8)
            }
            return state
        }
    }

    func prepareAgentDirectory() throws {
        try locked {
            let guide = root.appendingPathComponent("AGENTS.md")
            if try exists(guide) { try checkEntry(guide, directory: false); return }
            let instructions = """
            Read SCHEMA.md for this wiki's conventions and wiki/index.md to find pages.
            Keep original sources in raw/ intact. Discuss changes with the reader, preserve citations
            and handwritten text, and record filed changes in wiki/log.md. The app refreshes the index
            from Markdown filenames and page summaries. Keep personal pages in wiki/.
            """
            try Data(instructions.utf8).write(to: guide, options: .withoutOverwriting)
        }
    }

    struct Change: Codable {
        let title: String
        let before: String?
        let after: String
    }
    // The intent file makes a multi-page ingest and its index/log recoverable after interruption.
    private func recover() throws {
        guard let intent = try read(journal) else { return }
        let changes = try JSONDecoder().decode([Change].self, from: Data(intent.utf8))
        for change in changes {
            guard Self.validName(change.title) else { throw WikiError("Invalid pending page name.") }
            let url = try pageURL(change.title)
            let value = try read(url)
            if value == change.after { continue }
            guard value == change.before else { throw WikiError("A pending wiki update conflicts with an external edit to \(change.title).") }
            try change.after.write(to: url, atomically: true, encoding: .utf8)
        }
        try fm.removeItem(at: journal)
    }
    func commit(_ edits: [WikiPage], basedOn base: WikiSnapshot, operation: String, detail: String, reviewedSource: (name: String, text: String)? = nil) throws {
        try locked {
            let current = try snapshot()
            if let reviewedSource {
                guard current.schema == base.schema, try readSourceText(reviewedSource.name) == reviewedSource.text else {
                    throw WikiError("The source or wiki conventions changed during review. Select the source again to review its current evidence.")
                }
            }
            var updated = current.pages
            var changes: [Change] = []
            var seen = Set<String>()
            for edit in edits {
                guard Self.validTitle(edit.title), seen.insert(edit.title.lowercased()).inserted else {
                    throw WikiError("Choose a unique page title without path or wiki-link characters.")
                }
                let previous = current.page(edit.title)
                guard previous == base.page(edit.title) else { throw WikiError("“\(edit.title)” changed on disk. Reload before saving.") }
                let title = previous?.title ?? edit.title
                updated.removeAll { $0.title == title }
                updated.append(WikiPage(title: title, body: edit.body))
                changes.append(Change(title: title, before: previous?.body, after: edit.body))
            }
            let index = WikiCatalog.markdown(updated)
            if current.index != index { changes.append(Change(title: "index", before: try read(pageURL("index")), after: index)) }
            let date = Date().formatted(.iso8601.year().month().day())
            let entry = detail.components(separatedBy: .newlines).joined(separator: " ")
            let log = (current.log.isEmpty ? "# Activity\n" : current.log) + "\n## [\(date)] \(operation) | \(entry)\n"
            changes.append(Change(title: "log", before: try read(pageURL("log")), after: log))
            try JSONEncoder().encode(changes).write(to: journal, options: .atomic)
            try recover()
        }
    }
    func saveSchema(_ schema: String, previous: String) throws {
        guard schema.count <= 2400 else { throw WikiError("Keep the conventions within the on-device model’s 2,400-character budget.") }
        try locked {
            guard try read(schemaURL) == previous else { throw WikiError("The schema changed on disk. Reload it before saving.") }
            try schema.write(to: schemaURL, atomically: true, encoding: .utf8)
        }
    }
    /// Capture only the three wiki layers. The separate Projects directory can hold other checkouts.
    func revisions(saving message: String? = nil) throws -> String {
        try locked {
            let directory = root.appending(path: ".history.git")
            if try exists(directory) { try checkEntry(directory, directory: true) }
            let history = WikiHistory(root: root)
            if let message {
                let pages = try files(in: pagesFolder).filter { $0.pathExtension.lowercased() == "md" }
                let tracked = [schemaURL] + pages + (try sourceFiles()) + (try attachments())
                for file in tracked { try checkEntry(file, directory: false) }
                try history.save(files: tracked, message: message.isEmpty ? "Wiki revision" : message)
            }
            return try history.log()
        }
    }

    private static func requireLocal(_ url: URL) throws {
        let resolved = url.resolvingSymlinksInPath()
        let values = try resolved.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey])
        let cloud = ["/Library/CloudStorage/", "/Library/Mobile Documents/"]
        guard values.volumeIsLocal == true, values.isUbiquitousItem != true,
              !cloud.contains(where: { (resolved.path + "/").contains($0) }) else {
            throw WikiError("Choose a local folder or downloaded file outside a cloud or network folder.")
        }
    }
    func importSource(_ url: URL, attachment: Bool = false) throws -> String {
        let name = url.lastPathComponent
        guard url.isFileURL, Self.validTitle("Source - " + name), Self.validName(name) else { throw WikiError("Choose a local file with a plain filename.") }
        guard name != "assets", !attachment || WikiSource.isImage(url) else { throw WikiError("Choose an image attachment with a plain filename.") }
        let resolved = url.resolvingSymlinksInPath()
        try Self.requireLocal(resolved)
        try checkEntry(resolved, directory: false)
        return try locked {
            let folder = attachment ? assets : raw
            try ensureDirectory(folder)
            let destination = folder.appendingPathComponent(name)
            if try exists(destination) { throw WikiError("“\(name)” is already in Sources. Select it there to ingest it.") }
            // Copy to a private staging file first so a failed import never leaves a partial original.
            let stage = folder.appendingPathComponent("." + UUID().uuidString)
            defer { try? fm.removeItem(at: stage) }
            try fm.copyItem(at: resolved, to: stage)
            try fm.moveItem(at: stage, to: destination)
            return name
        }
    }
    func sourceText(_ name: String) throws -> String {
        try locked { try readSourceText(name) }
    }
    private func readSourceText(_ name: String) throws -> String {
        guard Self.validName(name) else { throw WikiError("Invalid source name.") }
        let url = raw.appendingPathComponent(name)
        try checkEntry(url, directory: false)
        let original = try WikiSource.text(at: url)
        guard ["md", "markdown"].contains(url.pathExtension.lowercased()) else { return original }
        let images = try attachments().filter { WikiSource.isImage($0) }
        let referenced = WikiSource.attachmentNames(in: original)
        var parts = [original]
        for image in images where referenced.contains(image.lastPathComponent) {
            try checkEntry(image, directory: false)
            let details = try WikiSource.text(at: image)
            parts.append("Local attachment: assets/" + image.lastPathComponent + "\n" + details)
        }
        return parts.joined(separator: "\n\n")
    }
    func sourceURL(_ name: String) throws -> URL {
        guard Self.validName(name) else { throw WikiError("Invalid source name.") }
        return try locked {
            let url = raw.appendingPathComponent(name)
            try checkEntry(url, directory: false)
            return url
        }
    }
}
