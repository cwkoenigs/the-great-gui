import Foundation
import Observation

/// The preview is the renderer's answer for one exact set of inputs. Never show an earlier
/// answer under a new name, scaffold version or purpose.
@MainActor @Observable
final class ScaffoldPreview {
    let workspace: ProjectWorkspace
    init(workspace: ProjectWorkspace = .init()) { self.workspace = workspace }
    struct Identity: Codable, Equatable {
        let id: String
        let version: Int
        let hash: String
    }

    struct Entry: Decodable, Identifiable {
        let id: String
        let version: Int
        let hash: String
        let title: String
        var identity: Identity { .init(id: id, version: version, hash: hash) }
    }

    struct Question: Decodable {
        let key: String
        let label: String
        let example: String?
        let `default`: String?
    }

    struct Catalog: Decodable {
        let scaffolds: [Entry]
        let questions: [Question]
    }

    struct Request: Codable, Equatable {
        var contract = 1
        let scaffold: Identity
        let answers: [String: String]
        var edits: [FileEdit]?
        var template_edits: [FileEdit]?
    }

    struct Template: Decodable, Equatable {
        let path: String
        let base: String
        let content: String
    }

    struct File: Decodable, Identifiable, Equatable {
        var path: String
        var content: String
        var base: String?
        var editable: Bool?
        var removable: Bool?
        var template: Template?
        var isEdited = false
        var conflictingEdit: String?
        var movedFrom: String?
        enum CodingKeys: String, CodingKey {
            case path, content, base, editable, removable, template
            case movedFrom = "moved_from"
        }
        var id: String { path }
    }

    struct Result: Decodable {
        let scaffold: Identity
        let files: [File]
        var file_operations: Bool?
        var file_moves: Bool?
    }

    private(set) var catalog: Catalog?
    var selectedID = "" {
        didSet { if oldValue != selectedID { finishCreatedDraft() } }
    }
    var answers: [String: String] = [:] {
        didSet { if oldValue != answers { finishCreatedDraft() } }
    }
    var selectedPath = ""
    private(set) var catalogError: String?
    private(set) var loadingCatalog = false
    private(set) var previewError: String?
    private(set) var creating = false
    private var lastCreation: (request: Request, outcome: Creation)?
    private var finished: Request?
    private var rendered: [File] = []
    private var supportsFileOperations = false
    private var supportsFileMoves = false

    var request: Request? {
        guard let entry = catalog?.scaffolds.first(where: { $0.id == selectedID }) else { return nil }
        return Request(scaffold: entry.identity, answers: answers)
    }
    private var drafts: [String: ProjectFileEdits] = [:]
    private var createdDraftID: String?
    private var editorOpen = false
    private func finishCreatedDraft() {
        guard let createdDraftID else { return }
        drafts.removeValue(forKey: createdDraftID)
        self.createdDraftID = nil
        lastCreation = nil
    }

    func templateDidChange(_ identity: Identity) {
        guard let catalog, let entry = catalog.scaffolds.first(where: { $0.id == identity.id }),
              entry.identity != identity else { return }
        let updated = Entry(id: identity.id, version: identity.version, hash: identity.hash, title: entry.title)
        self.catalog = Catalog(scaffolds: catalog.scaffolds.map { $0.id == identity.id ? updated : $0 },
                               questions: catalog.questions)
    }

    private var draft: ProjectFileEdits { drafts[selectedID] ?? ProjectFileEdits() }
    var files: [File] { ready ? draft.apply(to: rendered) : [] }
    var editConflict: String? { ready && error == nil ? draft.conflict(in: rendered) : nil }
    var editRequest: Request? { ready && error == nil ? request : nil }
    var editingAvailable: Bool { editRequest != nil && !creating && !loadingCatalog }
    var fileStructureAvailable: Bool { editingAvailable && supportsFileOperations }
    var fileMovesAvailable: Bool { fileStructureAvailable && supportsFileMoves }
    func setEditorOpen(_ open: Bool) throws {
        if open && (editorOpen || !editingAvailable) { throw ProjectFileEdits.stale }
        editorOpen = open
    }

    func discardConflictingEdits() throws {
        guard editingAvailable, !editorOpen else { throw ProjectFileEdits.stale }
        drafts[selectedID]?.discardConflicts(in: rendered)
        selectVisibleFile()
    }

    func saveProject(file: File, content: String, for input: Request) throws {
        guard editingAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        try drafts[selectedID, default: ProjectFileEdits()].set(file: file, content: content, in: rendered)
        lastCreation = nil
    }

    func saveTemplate(file: File, content: String, for input: Request) async throws {
        guard let source = file.template, files.contains(file) else { throw ProjectFileEdits.stale }
        try await changeTemplate(.init(path: source.path, base: source.base, content: content), for: input)
    }

    func addProject(path: String, content: String, for input: Request) async throws {
        guard fileStructureAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        let before = draft
        var updated = before
        try updated.add(path: path, content: content, in: rendered)
        try await applyValidated(updated, replacing: before, selecting: path, for: input)
    }

    func moveProject(file: File, to path: String, for input: Request) async throws {
        guard fileMovesAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        let before = draft
        var updated = before
        try updated.move(file: file, to: path, in: rendered)
        try await applyValidated(updated, replacing: before, selecting: path, for: input)
    }

    private func applyValidated(_ updated: ProjectFileEdits, replacing before: ProjectFileEdits, selecting path: String,
                                for input: Request) async throws {
        try await ScaffoldCommand.validateProjectEdits(updated, for: input, workspace: workspace)
        guard fileStructureAvailable, input == editRequest, before == draft else { throw ProjectFileEdits.stale }
        drafts[selectedID] = updated
        selectedPath = path
        lastCreation = nil
    }

    func removeProject(file: File, for input: Request) throws {
        guard fileStructureAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        try drafts[selectedID, default: ProjectFileEdits()].remove(file: file, in: rendered)
        selectVisibleFile()
        lastCreation = nil
    }

    func addTemplate(path: String, content: String, for input: Request) async throws {
        guard fileStructureAvailable else { throw ProjectFileEdits.stale }
        try await changeTemplate(.add(path: path, content: content), for: input)
        if let added = files.first(where: { $0.template?.path == path }) { selectedPath = added.path }
    }

    func removeTemplate(file: File, for input: Request) async throws {
        guard fileStructureAvailable, file.removable == true, let source = file.template,
              files.contains(file) else { throw ProjectFileEdits.stale }
        try await changeTemplate(.remove(path: source.path, base: source.base), for: input)
    }

    func moveTemplate(file: File, to path: String, for input: Request) async throws {
        guard fileMovesAvailable, file.removable == true, let source = file.template, files.contains(file) else {
            throw ProjectFileEdits.stale
        }
        try await changeTemplate(.move(path: source.path, to: path, base: source.base), for: input, moving: file)
    }

    private func changeTemplate(_ edit: FileEdit, for input: Request, moving file: File? = nil) async throws {
        guard editingAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        let identity = try await ScaffoldCommand.saveTemplate(input, edit: edit, workspace: workspace)
        templateDidChange(identity)
        lastCreation = nil
        let refreshed = Request(scaffold: identity, answers: input.answers)
        guard request == refreshed else { return }
        await preview(refreshed)
        if let error { throw DocsBuild.Failure(message: "The scaffold was saved. Refresh to reload its files. " + error) }
        if refreshed == editRequest, let file, let path = edit.to,
           let renamed = rendered.first(where: { $0.template?.path == path }) {
            drafts[selectedID]?.relocateTemplate(from: file, to: renamed)
            if let visible = files.first(where: { $0.template?.path == path }) { selectedPath = visible.path }
        }
    }

    var error: String? { finished == request ? previewError : nil }
    var ready: Bool { finished != nil && finished == request }
    var selectedFile: File? { files.first { $0.path == selectedPath } }

    var canCreate: Bool { ready && error == nil && !loadingCatalog && !creating && !editorOpen && editConflict == nil }
    var creation: Creation? { lastCreation?.request == request ? lastCreation?.outcome : nil }

    struct Creation {
        let note: AppModel.Note
        let destination: URL
    }

    func create(_ input: Request, in parent: URL) async {
        guard canCreate, input == request, parent.isFileURL, let name = input.answers["name"] else { return }
        let destination = parent.appendingPathComponent(name, isDirectory: true)
        creating = true
        lastCreation = nil
        defer { creating = false }
        var change = input
        change.edits = draft.requestEdits
        let creationRequest = change
        let note: AppModel.Note
        do {
            note = try await Task.detached(priority: .userInitiated) { [workspace] in
                try ScaffoldCommand.create(creationRequest, in: parent, destination: destination, workspace: workspace)
            }.value
        } catch {
            note = .init(ok: false, text: "Couldn’t confirm project creation",
                         fix: "\(error.localizedDescription) Check \(destination.path) before trying again.")
        }
        lastCreation = (input, Creation(note: note, destination: destination))
        if note.ok { createdDraftID = input.scaffold.id }
    }

    func loadCatalog() async {
        guard !creating, !loadingCatalog else { return }
        loadingCatalog = true
        defer { loadingCatalog = false }
        catalog = nil
        catalogError = nil
        finished = nil
        do {
            let value: Catalog = try await Task.detached { [workspace] in
                try ScaffoldCommand.read(.catalog, body: nil, workspace: workspace)
            }.value
            guard Set(value.questions.map(\.key)).count == value.questions.count,
                  Set(value.scaffolds.map(\.id)).count == value.scaffolds.count else {
                throw DocsBuild.Failure(message: "ds-next returned duplicate catalog entries. Refresh after updating ds-next.")
            }
            setCatalog(value)
        } catch { catalogError = error.localizedDescription }
    }

    func setCatalog(_ value: Catalog) {
        answers = Dictionary(uniqueKeysWithValues: value.questions.map { question in
            (question.key, answers[question.key] ?? question.default ?? question.example ?? "")
        })
        if !value.scaffolds.contains(where: { $0.id == selectedID }) {
            selectedID = value.scaffolds.first?.id ?? ""
        }
        catalog = value
    }

    func preview(_ input: Request) async {
        guard !ready, input == request else { return }
        do {
            // Typing a project name should result in one render after the edit settles.
            try await Task.sleep(for: .milliseconds(300))
            let result: Result = try await Task.detached { [workspace] in
                try ScaffoldCommand.read(.preview, body: JSONEncoder().encode(input), workspace: workspace)
            }.value
            guard !Task.isCancelled, input == request else { return }
            guard result.scaffold == input.scaffold else {
                throw DocsBuild.Failure(message: "The scaffold changed. Refresh the catalog and try again.")
            }
            setFiles(result.files, for: input, fileOperations: result.file_operations == true, fileMoves: result.file_moves == true)
        } catch {
            guard !Task.isCancelled, input == request else { return }
            setFiles([], for: input)
            previewError = error.localizedDescription
        }
    }

    func setFiles(_ files: [File], for input: Request, fileOperations: Bool = false, fileMoves: Bool = false) {
        guard request == input else { return }
        rendered = files.sorted { $0.path < $1.path }
        supportsFileOperations = fileOperations
        supportsFileMoves = fileMoves
        finished = input
        previewError = nil
        selectVisibleFile()
    }

    private func selectVisibleFile() {
        let visible = files
        if !visible.contains(where: { $0.path == selectedPath }) {
            selectedPath = visible.first(where: { $0.path == "README.md" })?.path ?? visible.first?.path ?? ""
        }
    }
}

/// Catalog and preview are read-only. Creation runs only with an explicitly chosen parent.
enum ScaffoldCommand: String {
    case catalog, preview
    case saveSource = "save-template"

    private struct Envelope: Decodable {
        struct Problem: Decodable { let message: String }
        let contract: Int
        let op: String
        let ok: Bool
        let error: Problem?
    }

    static func read<T: Decodable>(_ operation: Self, body: Data?, workspace: ProjectWorkspace = .init()) throws -> T {
        let arguments: [String]
        switch operation {
        case .catalog: arguments = ["scaffolds", "--json"]
        case .preview: arguments = ["new", "--json", "--preview"]
        case .saveSource: arguments = ["new", "--json", "--save-template"]
        }
        let (status, line) = try DSNextCommand.run(arguments, body: body, deadline: 30, workspace: workspace)
        let decoder = JSONDecoder()
        guard let reply = try? decoder.decode(Envelope.self, from: line), reply.contract == 1, reply.op == operation.rawValue else {
            throw DocsBuild.Failure(message: "Install or update ds-next with scaffold preview support, then refresh.")
        }
        guard reply.ok, status == 0 else {
            throw DocsBuild.Failure(message: reply.error?.message ?? "ds-next could not load the scaffold.")
        }
        return try decoder.decode(T.self, from: line)
    }

    static func validateProjectEdits(_ edits: ProjectFileEdits, for input: ScaffoldPreview.Request, workspace: ProjectWorkspace = .init()) async throws {
        var candidate = input
        candidate.edits = edits.requestEdits
        let body = try JSONEncoder().encode(candidate)
        let result: ScaffoldPreview.Result = try await Task.detached {
            try read(.preview, body: body, workspace: workspace)
        }.value
        guard result.scaffold == input.scaffold, result.file_operations == true else { throw ProjectFileEdits.stale }
    }

    static func saveTemplate(_ input: ScaffoldPreview.Request, edit: FileEdit, workspace: ProjectWorkspace = .init()) async throws -> ScaffoldPreview.Identity {
        struct Reply: Decodable { let scaffold: ScaffoldPreview.Identity }
        return try await Task.detached(priority: .userInitiated) {
            var request = input
            request.template_edits = [edit]
            let reply: Reply = try read(.saveSource, body: JSONEncoder().encode(request), workspace: workspace)
            guard reply.scaffold.id == input.scaffold.id else { throw ProjectFileEdits.stale }
            return reply.scaffold
        }.value
    }

    private struct CreateReply: Decodable {
        struct Problem: Decodable { let message: String; let recovery: String? }
        let contract: Int
        let op: String
        let ok: Bool
        let state: String
        let path: String?
        let commit: String?
        let scaffold: ScaffoldPreview.Identity?
        let error: Problem?
    }

    static func create(_ input: ScaffoldPreview.Request, in parent: URL, destination: URL, workspace: ProjectWorkspace = .init()) throws -> AppModel.Note {
        let (status, line) = try DSNextCommand.run(["new", "--json", "--dir", parent.path],
                                     body: JSONEncoder().encode(input), deadline: 120, workspace: workspace)
        return try creationNote(line: line, status: status, input: input, destination: destination)
    }

    static func creationNote(line: Data, status: Int32, input: ScaffoldPreview.Request,
                             destination: URL) throws -> AppModel.Note {
        let invalid = DocsBuild.Failure(message: "ds-next returned an unexpected creation result.")
        guard let reply = try? JSONDecoder().decode(CreateReply.self, from: line),
              reply.contract == 1, reply.op == "create", reply.path == destination.path else { throw invalid }
        if reply.ok {
            guard reply.state == "complete", status == 0, reply.scaffold == input.scaffold,
                  let commit = reply.commit, !commit.isEmpty else { throw invalid }
            return .init(ok: true, text: "Project created", fix: "\(destination.path) · commit \(commit)")
        }
        guard let problem = reply.error else { throw invalid }
        let title: String
        switch (reply.state, status) {
        case ("none", 2): title = "Project wasn’t created"
        case ("partial", 1): title = "Project partially created"
        case ("committed", 1): title = "Project committed with a setup issue"
        default: throw invalid
        }
        return .init(ok: false, text: title,
                     fix: ([problem.message] + [problem.recovery].compactMap { $0 }).joined(separator: "\n"))
    }

}

enum DSNextCommand {
    static func run(_ arguments: [String], body: Data?, deadline: TimeInterval, workspace: ProjectWorkspace = .init()) throws -> (Int32, Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["ds-next"] + arguments
        process.environment = workspace.environment()
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let output = Pipe(), input = Pipe()
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem {
            guard process.isRunning else { return }
            let pid = process.processIdentifier
            if getpgid(pid) == pid {
                killpg(pid, SIGKILL)
            } else {
                kill(pid, SIGKILL)
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + deadline, execute: timeout)
        defer { timeout.cancel() }
        // The reader drains stdout concurrently with stdin so large inputs and launch failures
        // cannot leave the two sides waiting on full pipes.
        DispatchQueue.global().async {
            if let body { try? input.fileHandleForWriting.write(contentsOf: body) }
            try? input.fileHandleForWriting.close()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationReason == .uncaughtSignal {
            throw DocsBuild.Failure(message: "ds-next stopped before returning a result.")
        }
        let line = data.split(separator: 10).last.map { Data($0) } ?? Data()
        return (process.terminationStatus, line)
    }
}
