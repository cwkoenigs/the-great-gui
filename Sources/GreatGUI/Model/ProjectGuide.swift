import Foundation
import Observation

/// A fresh private directory per terminal. Each reviewed draft has its own handoff file.
private final class GuideEditDirectory {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("great-gui-guide-" + UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

@MainActor @Observable
final class ProjectGuide {
    let workspace: ProjectWorkspace
    init(workspace: ProjectWorkspace = .init()) { self.workspace = workspace }
    struct Event: Decodable {
        let files: [ScaffoldPreview.File]?
        let selection: String?
        let revision: UUID?
        let request: ScaffoldPreview.Request?
        let creating: Bool?
        let file_operations: Bool?
        let file_moves: Bool?
    }

    private struct Handoff: Encodable {
        let scaffold: ScaffoldPreview.Identity
        let edits: [FileEdit]
        let blocked: Bool
    }

    private(set) var session: CommandTerminalSession?
    private(set) var ended = false
    private(set) var failed = false
    private var rendered: [ScaffoldPreview.File] = []
    private var draft = ProjectFileEdits()
    private var directory: GuideEditDirectory?
    private var revision: UUID?
    private var creating = false
    private var editorOpen = false
    private var supportsFileOperations = false
    private var supportsFileMoves = false
    @ObservationIgnored var onTemplateSaved: ((ScaffoldPreview.Identity) -> Void)?
    private(set) var editRequest: ScaffoldPreview.Request?
    var selectedPath = ""
    var files: [ScaffoldPreview.File] { draft.apply(to: rendered) }
    var editingAvailable: Bool { !ended && !creating && revision != nil && editRequest != nil && directory != nil }
    var fileStructureAvailable: Bool { editingAvailable && supportsFileOperations }
    var fileMovesAvailable: Bool { editingAvailable && supportsFileMoves }
    var editConflict: String? { draft.conflict(in: rendered) }

    func start(in parent: URL? = nil) {
        guard session == nil || ended else { return }
        rendered = []
        revision = nil
        editRequest = nil
        draft = ProjectFileEdits()
        editorOpen = false
        supportsFileOperations = false
        supportsFileMoves = false
        creating = false
        selectedPath = ""
        ended = false
        failed = false
        session = nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        let developer = home.appendingPathComponent("Developer", isDirectory: true)
        let cwd = parent ?? (FileManager.default.isReadableFile(atPath: developer.path) ? developer : home)
        var environment = workspace.environment()
        do {
            let folder = try GuideEditDirectory()
            directory = folder
            environment["GREAT_GUI_GUIDE_SESSION"] = folder.url.path
        } catch {
            ended = true
            failed = true
            return
        }
        let run = AppModel.RunState(name: "New Project", run: "ds-next project-guide --gui", cwd: cwd.path,
                                    interactive: true, env: environment)
        session = CommandTerminalSession(run: run, mode: .projectGuide, guideEvent: { [weak self] data in
            self?.receive(data)
        }) { [weak self] code in
            self?.ended = true
            self?.failed = code != 0
            self?.directory = nil
        }
    }

    func receive(_ data: Data) {
        guard let event = try? JSONDecoder().decode(Event.self, from: data) else { return }
        if let creating = event.creating { self.creating = creating }
        if let files = event.files {
            rendered = files
            draft = ProjectFileEdits()
            editorOpen = false
            revision = event.revision
            editRequest = event.request
            supportsFileOperations = event.file_operations == true
            supportsFileMoves = event.file_moves == true
            selectedPath = files.first(where: { $0.path == "README.md" })?.path ?? files.first?.path ?? ""
        }
        if let path = event.selection, files.contains(where: { $0.path == path }) {
            selectedPath = path
        }
    }

    private func publish(_ changes: ProjectFileEdits, blocked: Bool) throws {
        guard editingAvailable, let revision, let directory, let editRequest else { throw ProjectFileEdits.stale }
        let state = Handoff(scaffold: editRequest.scaffold, edits: changes.requestEdits ?? [],
                            blocked: blocked || changes.conflict(in: rendered) != nil)
        // The terminal takes this same lock for its final read and create. A late editor
        // cannot report a successful save once ds-next has accepted the reviewed files.
        let basename = revision.uuidString.lowercased()
        let lock = directory.url.appendingPathComponent(basename + ".lock", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: false)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            throw DocsBuild.Failure(message: "The terminal is confirming this project. Return to the guide to see its result.")
        }
        defer { try? FileManager.default.removeItem(at: lock) }
        let url = directory.url.appendingPathComponent(basename + ".json")
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }

    func setEditorOpen(_ open: Bool) throws {
        if !open && !editorOpen { return }
        guard !open || !editorOpen else { throw ProjectFileEdits.stale }
        try publish(draft, blocked: open)
        editorOpen = open
    }

    func discardConflictingEdits() throws {
        var updated = draft
        updated.discardConflicts(in: rendered)
        try publish(updated, blocked: editorOpen)
        draft = updated
        repairSelection()
    }

    private func repairSelection() {
        let current = files
        if !current.contains(where: { $0.path == selectedPath }) {
            selectedPath = current.first(where: { $0.path == "README.md" })?.path ?? current.first?.path ?? ""
        }
    }

    func saveProject(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) throws {
        guard input == editRequest else { throw ProjectFileEdits.stale }
        var updated = draft
        try updated.set(file: file, content: content, in: rendered)
        try publish(updated, blocked: editorOpen)
        draft = updated
    }

    func saveTemplate(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) async throws {
        guard let template = file.template, files.contains(file) else { throw ProjectFileEdits.stale }
        let edit = FileEdit(path: template.path, base: template.base, content: content)
        try await saveTemplate(edit, for: input)
    }

    func addProject(path: String, content: String, for input: ScaffoldPreview.Request) async throws {
        guard fileStructureAvailable else { throw ProjectFileEdits.stale }
        try await validateAndSelect(path, for: input) { try $0.add(path: path, content: content, in: rendered) }
    }

    func moveProject(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws {
        guard fileMovesAvailable else { throw ProjectFileEdits.stale }
        try await validateAndSelect(path, for: input) { try $0.move(file: file, to: path, in: rendered) }
    }

    private func validateAndSelect(_ path: String, for input: ScaffoldPreview.Request,
                                   change: (inout ProjectFileEdits) throws -> Void) async throws {
        guard input == editRequest else { throw ProjectFileEdits.stale }
        let current = revision
        let original = draft
        var updated = original
        try change(&updated)
        try await ScaffoldCommand.validateProjectEdits(updated, for: input, workspace: workspace)
        guard current == revision, input == editRequest, draft == original else { throw ProjectFileEdits.stale }
        try publish(updated, blocked: editorOpen)
        draft = updated
        selectedPath = path
    }

    func removeProject(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) throws {
        guard fileStructureAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        var updated = draft
        try updated.remove(file: file, in: rendered)
        try publish(updated, blocked: editorOpen)
        draft = updated
        repairSelection()
    }

    func addTemplate(path: String, content: String, for input: ScaffoldPreview.Request) async throws {
        guard fileStructureAvailable else { throw ProjectFileEdits.stale }
        try await saveTemplate(.add(path: path, content: content), for: input)
        if let added = files.first(where: { $0.template?.path == path }) { selectedPath = added.path }
    }

    func removeTemplate(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) async throws {
        guard fileStructureAvailable, file.removable == true, let template = file.template,
              files.contains(file) else { throw ProjectFileEdits.stale }
        try await saveTemplate(.remove(path: template.path, base: template.base), for: input)
    }

    func moveTemplate(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws {
        guard fileMovesAvailable, file.removable == true, let source = file.template,
              files.contains(file) else { throw ProjectFileEdits.stale }
        try await saveTemplate(.move(path: source.path, to: path, base: source.base), for: input,
                               moving: (file, path))
    }

    private func saveTemplate(_ edit: FileEdit, for input: ScaffoldPreview.Request,
                              moving: (file: ScaffoldPreview.File, path: String)? = nil) async throws {
        guard editingAvailable, input == editRequest else { throw ProjectFileEdits.stale }
        let current = revision
        let identity = try await ScaffoldCommand.saveTemplate(input, edit: edit, workspace: workspace)
        onTemplateSaved?(identity)
        let refreshed = ScaffoldPreview.Request(scaffold: identity, answers: input.answers)
        do {
            let result: ScaffoldPreview.Result = try await Task.detached { [workspace] in
                try ScaffoldCommand.read(.preview, body: JSONEncoder().encode(refreshed), workspace: workspace)
            }.value
            guard current == revision, input == editRequest, result.scaffold == identity else { throw ProjectFileEdits.stale }
            if let moving {
                guard let destination = result.files.first(where: { $0.template?.path == moving.path }) else {
                    throw ProjectFileEdits.stale
                }
                draft.relocateTemplate(from: moving.file, to: destination)
            }
            rendered = result.files
            editRequest = refreshed
            supportsFileOperations = result.file_operations == true
            supportsFileMoves = result.file_moves == true
            try publish(draft, blocked: editorOpen)
            if let moving, let moved = files.first(where: { $0.template?.path == moving.path }) {
                selectedPath = moved.path
            }
            repairSelection()
        } catch {
            throw DocsBuild.Failure(message: "The template was saved. Start a new preview to load it. " + error.localizedDescription)
        }
    }
}
