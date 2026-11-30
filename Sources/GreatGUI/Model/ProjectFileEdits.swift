import Foundation

struct FileEdit: Codable, Equatable {
    fileprivate enum Operation: String, Codable { case add, remove, replace, move }
    let path: String
    fileprivate let op: Operation?
    let base: String?
    let content: String?
    let to: String?

    init(path: String, base: String, content: String) {
        self.init(path: path, op: nil, base: base, content: content)
    }

    private init(path: String, op: Operation?, base: String?, content: String?, to: String? = nil) {
        self.path = path
        self.op = op
        self.base = base
        self.content = content
        self.to = to
    }

    static func add(path: String, content: String) -> Self {
        Self(path: path, op: .add, base: nil, content: content)
    }

    static func remove(path: String, base: String) -> Self {
        Self(path: path, op: .remove, base: base, content: nil)
    }

    static func move(path: String, to: String, base: String, content: String? = nil) -> Self {
        Self(path: path, op: .move, base: base, content: content, to: to)
    }
}

struct ProjectFileEdits: Equatable {
    static let stale = DocsBuild.Failure(message: "The preview changed. Reopen the file to review its current contents.")
    // Existing files keep their original identity across moves. A new file can reuse a vacated path.
    private var changes: [String: FileEdit] = [:]
    private var additions: [String: String] = [:]

    var requestEdits: [FileEdit]? {
        let edits = changes.keys.sorted().compactMap { changes[$0] }
            + additions.sorted { $0.key < $1.key }.map { FileEdit.add(path: $0.key, content: $0.value) }
        return edits.isEmpty ? nil : edits
    }

    private func collides(_ path: String, with existing: String) -> Bool {
        for (a, b) in zip(path.components(separatedBy: "/"), existing.components(separatedBy: "/")) {
            if a == b { continue }
            return a.caseInsensitiveCompare(b) == .orderedSame
        }
        return true
    }

    private struct Resolution {
        var files: [ScaffoldPreview.File] = []
        var staleSources = Set<String>()
        var blockedAdditions = Set<String>()
    }

    private func resolve(_ files: [ScaffoldPreview.File]) -> Resolution {
        var result = Resolution()
        var applicable = changes.filter { path, change in
            guard let file = files.first(where: { $0.path == path }), file.base == change.base else { return false }
            return change.op == .remove || change.op == .move ? file.removable == true : file.editable == true
        }
        // A stale move keeps its source in place. That may in turn block another move
        // into the source's path, so check until all remaining destinations are free.
        while true {
            let fixed = files.filter { applicable[$0.path]?.op != .move && applicable[$0.path]?.op != .remove }
            let blocked = applicable.values.filter { change in
                guard let to = change.to else { return false }
                return fixed.contains { collides(to, with: $0.path) }
            }
            if blocked.isEmpty { break }
            for change in blocked { applicable.removeValue(forKey: change.path) }
        }
        result.staleSources = Set(changes.keys).subtracting(applicable.keys)
        for var file in files {
            if let change = applicable[file.path] {
                if change.op == .remove { continue }
                if let to = change.to {
                    file.movedFrom = file.path
                    file.path = to
                }
                file.content = change.content ?? file.content
                file.isEdited = true
            } else if file.editable == true {
                file.conflictingEdit = changes[file.path]?.content
            }
            result.files.append(file)
        }
        for (path, content) in additions {
            if result.files.contains(where: { collides(path, with: $0.path) }) {
                result.blockedAdditions.insert(path)
                if let index = result.files.firstIndex(where: { $0.path == path && $0.editable == true }) {
                    result.files[index].conflictingEdit = content
                }
            } else {
                result.files.append(.init(path: path, content: content, base: "", editable: true, removable: true, isEdited: true))
            }
        }
        result.files.sort { $0.path < $1.path }
        return result
    }

    func conflict(in files: [ScaffoldPreview.File]) -> String? {
        let result = resolve(files)
        let paths = result.staleSources.union(result.blockedAdditions).sorted()
        guard !paths.isEmpty else { return nil }
        return "The preview changed for " + paths.joined(separator: ", ") + ". Review the affected files or restore the earlier inputs."
    }

    mutating func discardConflicts(in files: [ScaffoldPreview.File]) {
        let result = resolve(files)
        for path in result.staleSources { changes.removeValue(forKey: path) }
        for path in result.blockedAdditions { additions.removeValue(forKey: path) }
    }

    func apply(to files: [ScaffoldPreview.File]) -> [ScaffoldPreview.File] { resolve(files).files }

    private func requireFree(_ path: String, among files: [ScaffoldPreview.File]) throws {
        if files.contains(where: { collides(path, with: $0.path) }) {
            throw DocsBuild.Failure(message: "That path conflicts with a file or folder in this project. Choose another path.")
        }
    }

    mutating func add(path: String, content: String, in files: [ScaffoldPreview.File]) throws {
        try requireFree(path, among: apply(to: files))
        if changes[path]?.op == .remove, let original = files.first(where: { $0.path == path }),
           let base = original.base, base == changes[path]?.base {
            changes[path] = original.content == content ? nil : FileEdit(path: path, base: base, content: content)
        } else {
            additions[path] = content
        }
    }

    mutating func remove(file: ScaffoldPreview.File, in files: [ScaffoldPreview.File]) throws {
        guard file.removable == true, let base = file.base, apply(to: files).contains(file) else { throw Self.stale }
        if base.isEmpty {
            additions.removeValue(forKey: file.path)
        } else {
            let origin = file.movedFrom ?? file.path
            changes[origin] = .remove(path: origin, base: base)
        }
    }

    mutating func move(file: ScaffoldPreview.File, to path: String, in files: [ScaffoldPreview.File]) throws {
        let visible = apply(to: files)
        guard file.removable == true, visible.contains(file) else { throw Self.stale }
        guard file.path != path else { throw DocsBuild.Failure(message: "Enter a different filename or folder.") }
        guard file.conflictingEdit == nil else { throw DocsBuild.Failure(message: "Review the conflicting edit before moving this file.") }
        try requireFree(path, among: visible.filter { $0.path != file.path })
        try record(file, at: path, content: file.content, in: files)
    }

    mutating func set(file: ScaffoldPreview.File, content: String, in files: [ScaffoldPreview.File]) throws {
        guard file.editable == true, apply(to: files).contains(file) else { throw Self.stale }
        try record(file, at: file.path, content: content, in: files)
    }

    private mutating func record(_ file: ScaffoldPreview.File, at path: String, content: String, in files: [ScaffoldPreview.File]) throws {
        if file.base == "", additions[file.path] != nil {
            additions.removeValue(forKey: file.path)
            additions[path] = content
            return
        }
        let origin = file.movedFrom ?? file.path
        guard let original = files.first(where: { $0.path == origin }), let base = original.base else { throw Self.stale }
        if file.conflictingEdit != nil { additions.removeValue(forKey: file.path) }
        if path == origin {
            changes[origin] = content == original.content ? nil : FileEdit(path: origin, base: base, content: content)
        } else {
            changes[origin] = .move(path: origin, to: path, base: base, content: content == original.content ? nil : content)
        }
    }

    // Moving the reusable source also moves the baseline for this project's pending edit.
    // A separate project destination continues to win. Keep the digest so a changed render conflicts.
    mutating func relocateTemplate(from old: ScaffoldPreview.File, to new: ScaffoldPreview.File) {
        let origin = old.movedFrom ?? old.path
        guard origin != new.path, changes[new.path] == nil, let edit = changes[origin], let base = edit.base else { return }
        changes.removeValue(forKey: origin)
        if let to = edit.to, to != new.path {
            changes[new.path] = .move(path: new.path, to: to, base: base, content: edit.content)
        } else if edit.op == .remove {
            changes[new.path] = .remove(path: new.path, base: base)
        } else if let content = edit.content {
            changes[new.path] = FileEdit(path: new.path, base: base, content: content)
        }
    }
}
