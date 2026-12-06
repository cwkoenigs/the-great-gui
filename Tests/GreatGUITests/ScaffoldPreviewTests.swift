import XCTest
@testable import GreatGUI

final class ScaffoldPreviewTests: XCTestCase {
    func testDraftMovesKeepFileIdentityAndAllowReusingAPath() throws {
        let first = ScaffoldPreview.File(path: "a.txt", content: "A", base: "first", editable: true, removable: true)
        let second = ScaffoldPreview.File(path: "b.txt", content: "B", base: "second", editable: true, removable: true)
        let original = [first, second]
        var draft = ProjectFileEdits()
        func row(_ path: String) throws -> ScaffoldPreview.File {
            try XCTUnwrap(draft.apply(to: original).first { $0.path == path })
        }
        XCTAssertThrowsError(try draft.move(file: first, to: second.path, in: original))
        try draft.move(file: first, to: "sub/a.md", in: original)
        try draft.set(file: row("sub/a.md"), content: "", in: original)
        try draft.move(file: second, to: first.path, in: original)
        try draft.move(file: row("sub/a.md"), to: second.path, in: original)
        XCTAssertEqual(try row(second.path).movedFrom, first.path)
        XCTAssertEqual(try row(second.path).content, "")
        XCTAssertEqual(try row(first.path).content, "B")
        XCTAssertNil(draft.conflict(in: original))
        XCTAssertEqual(draft.requestEdits, [.move(path: first.path, to: second.path, base: "first", content: ""),
                                            .move(path: second.path, to: first.path, base: "second")])

        var changed = first
        changed.base = "new first"
        XCTAssertNotNil(draft.conflict(in: [changed, second]))
        XCTAssertEqual(draft.apply(to: [changed, second]).map(\.path), [first.path, second.path])
        try draft.remove(file: row(first.path), in: original)
        try draft.add(path: first.path, content: "new A", in: original)
        try draft.move(file: row(first.path), to: "notes/new.md", in: original)
        XCTAssertNil(try row("notes/new.md").movedFrom)
        XCTAssertEqual(try row("notes/new.md").content, "new A")
        try draft.move(file: row(second.path), to: first.path, in: original)
        XCTAssertEqual(draft.requestEdits, [.init(path: first.path, base: "first", content: ""),
                                            .remove(path: second.path, base: "second"),
                                            .add(path: "notes/new.md", content: "new A")])
    }

    @MainActor
    func testMoveInAProjectAndItsTemplate() async throws {
        let importRoot = try disposableCanonPath()
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: parent) }
        let workspace = ProjectWorkspace(wikiRoot: parent.appending(path: "Notes"))
        XCTAssertNotEqual(workspace.root.path, importRoot)
        let canonPath = workspace.root.path
        let preview = ScaffoldPreview(workspace: workspace)
        await preview.loadCatalog()
        preview.selectedID = "python-cli"
        preview.answers = ["name": "first-project", "purpose": "Review file moves.", "owner": "Example team"]
        let first = try XCTUnwrap(preview.request)
        await preview.preview(first)
        XCTAssertTrue(preview.fileMovesAvailable)
        let name = UUID().uuidString.lowercased() + ".md"
        let source = "docs/" + name
        let destination = "src/__package__/notes/" + name
        let contents = "# {{name}}\n"
        try await preview.addTemplate(path: source, content: contents, for: first)
        let input = try XCTUnwrap(preview.request)
        let initial = try XCTUnwrap(preview.selectedFile)
        try preview.saveProject(file: initial, content: "one project only\n", for: input)
        let edited = try XCTUnwrap(preview.selectedFile)
        try await preview.moveProject(file: edited, to: "guide/draft.md", for: input)
        let moved = try XCTUnwrap(preview.selectedFile)
        XCTAssertEqual(moved.path, "guide/draft.md")
        XCTAssertEqual(moved.template?.path, source)
        do {
            try await preview.moveProject(file: moved, to: "../outside", for: input)
            XCTFail("Accepted a path outside the project")
        } catch { XCTAssertEqual(preview.selectedFile, moved) }
        try await preview.moveTemplate(file: moved, to: destination, for: input)
        let refreshed = try XCTUnwrap(preview.request)
        let canonicalFolder = URL(fileURLWithPath: canonPath).appendingPathComponent("scaffolds/python-cli/files")
        XCTAssertEqual(try String(contentsOf: canonicalFolder.appendingPathComponent(destination), encoding: .utf8), contents)
        XCTAssertFalse(FileManager.default.fileExists(atPath: canonicalFolder.appendingPathComponent(source).path))
        XCTAssertEqual(preview.selectedFile?.path, moved.path)
        XCTAssertEqual(preview.selectedFile?.template?.path, destination)
        XCTAssertTrue(preview.canCreate, preview.editConflict ?? "")
        await preview.create(refreshed, in: parent)
        XCTAssertTrue(preview.creation?.note.ok == true, preview.creation?.note.fix ?? "")
        let folder = parent.appendingPathComponent("first-project")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(moved.path), encoding: .utf8), edited.content)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(source).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("src/first_project/notes/" + name).path))
        preview.answers["name"] = "next-project"
        await preview.preview(try XCTUnwrap(preview.request))
        XCTAssertEqual(preview.files.first { $0.path == "src/next_project/notes/" + name }?.content, "# next-project\n")
        XCTAssertFalse(preview.files.contains { $0.path == moved.path || $0.path == source })
    }

    func testAddingEditingAndRemovingAFileInTheSameDraft() throws {
        let readme = ScaffoldPreview.File(path: "README.md", content: "hello", base: "original", editable: true, removable: true)
        let baseline = [readme]
        var draft = ProjectFileEdits()
        try draft.add(path: "docs/notes.md", content: "", in: baseline)
        let added = try XCTUnwrap(draft.apply(to: baseline).first { $0.path == "docs/notes.md" })
        XCTAssertTrue(added.isEdited)
        XCTAssertThrowsError(try draft.add(path: "Docs/other.md", content: "", in: baseline))
        XCTAssertThrowsError(try draft.add(path: "docs", content: "", in: baseline))
        try draft.set(file: added, content: "notes", in: baseline)
        XCTAssertEqual(draft.requestEdits, [.add(path: added.path, content: "notes")])
        let incoming = ScaffoldPreview.File(path: added.path, content: "from canon", base: "new", editable: true, removable: true)
        let refreshed = baseline + [incoming]
        XCTAssertNotNil(draft.conflict(in: refreshed))
        let conflicting = try XCTUnwrap(draft.apply(to: refreshed).first { $0.path == incoming.path })
        XCTAssertEqual(conflicting.content, "from canon")
        XCTAssertEqual(conflicting.conflictingEdit, "notes")
        var reconciled = draft
        try reconciled.set(file: conflicting, content: "merged", in: refreshed)
        XCTAssertEqual(reconciled.requestEdits, [FileEdit(path: incoming.path, base: "new", content: "merged")])
        XCTAssertThrowsError(try draft.remove(file: added, in: baseline))
        let current = try XCTUnwrap(draft.apply(to: baseline).first { $0.path == added.path })
        try draft.remove(file: current, in: baseline)
        XCTAssertNil(draft.requestEdits)
        try draft.remove(file: readme, in: baseline)
        XCTAssertEqual(draft.requestEdits, [.remove(path: readme.path, base: "original")])
        XCTAssertTrue(draft.apply(to: baseline).isEmpty)
        var revised = readme
        revised.base = "changed"
        XCTAssertNotNil(draft.conflict(in: [revised]))
        XCTAssertEqual(draft.apply(to: [revised]), [revised])
        try draft.add(path: readme.path, content: readme.content, in: baseline)
        XCTAssertNil(draft.requestEdits)
    }

    @MainActor
    func testFileListChangesInProjectAndReusableScaffold() async throws {
        let importRoot = try disposableCanonPath()
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: parent) }
        let workspace = ProjectWorkspace(wikiRoot: parent.appending(path: "Notes"))
        XCTAssertNotEqual(workspace.root.path, importRoot)
        let canonPath = workspace.root.path
        let preview = ScaffoldPreview(workspace: workspace)
        await preview.loadCatalog()
        preview.selectedID = "python-cli"
        preview.answers = ["name": "first-example", "purpose": "Test file lists.", "owner": "Example team"]
        let input = try XCTUnwrap(preview.request)
        await preview.preview(input)
        XCTAssertTrue(preview.fileStructureAvailable)

        let filename = "example_" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "") + ".py"
        let sourcePath = "src/__package__/" + filename
        try await preview.addTemplate(path: sourcePath, content: "# {{name}}\n", for: input)
        let updated = try XCTUnwrap(preview.request)
        let source = try XCTUnwrap(preview.selectedFile)
        XCTAssertEqual(source.path, "src/first_example/" + filename)
        XCTAssertEqual(source.content, "# first-example\n")
        XCTAssertEqual(updated.scaffold.version, input.scaffold.version + 1)
        let shared = URL(fileURLWithPath: canonPath).appendingPathComponent("scaffolds/python-cli/files/" + sourcePath)
        XCTAssertEqual(try String(contentsOf: shared, encoding: .utf8), "# {{name}}\n")

        let readme = try XCTUnwrap(preview.files.first { $0.path == "README.md" })
        try preview.removeProject(file: readme, for: updated)
        XCTAssertThrowsError(try preview.removeProject(file: XCTUnwrap(preview.files.first { $0.path == ".ds/manifest.toml" }), for: updated))
        do {
            try await preview.addProject(path: "../outside", content: "", for: updated)
            XCTFail("Accepted a path outside the project")
        } catch { XCTAssertFalse(preview.files.contains { $0.path == "../outside" }) }
        let notes = "docs/one-off.md"
        try await preview.addProject(path: notes, content: "one project\n", for: updated)
        XCTAssertEqual(preview.selectedFile?.path, notes)
        await preview.create(updated, in: parent)
        XCTAssertTrue(preview.creation?.note.ok == true, preview.creation?.note.fix ?? "")
        let project = parent.appendingPathComponent("first-example")
        XCTAssertEqual(try String(contentsOf: project.appendingPathComponent(notes), encoding: .utf8), "one project\n")
        XCTAssertFalse(fm.fileExists(atPath: project.appendingPathComponent(readme.path).path))
        XCTAssertEqual(try String(contentsOf: project.appendingPathComponent(source.path), encoding: .utf8), source.content)

        preview.answers["name"] = "second-example"
        let second = try XCTUnwrap(preview.request)
        await preview.preview(second)
        XCTAssertTrue(preview.files.contains { $0.path == readme.path })
        XCTAssertFalse(preview.files.contains { $0.path == notes })
        let secondSource = try XCTUnwrap(preview.files.first { $0.path == "src/second_example/" + filename })
        XCTAssertEqual(secondSource.content, "# second-example\n")
        preview.selectedPath = secondSource.path
        try await preview.removeTemplate(file: secondSource, for: second)
        XCTAssertEqual(preview.request?.scaffold.version, updated.scaffold.version + 1)
        XCTAssertFalse(fm.fileExists(atPath: shared.path))
        XCTAssertFalse(preview.files.contains { $0.path == secondSource.path })
        XCTAssertNotNil(preview.selectedFile)
        XCTAssertTrue(fm.fileExists(atPath: project.appendingPathComponent(source.path).path))
    }

    @MainActor
    func testChangedInputsPreserveCompatibleEditsAndBlockCreationOnConflict() throws {
        let preview = ScaffoldPreview()
        preview.setCatalog(.init(scaffolds: [.init(id: "one", version: 1, hash: "abc", title: "One")],
                                 questions: [.init(key: "name", label: "Name", example: "first", default: nil)]))
        let input = try XCTUnwrap(preview.request)
        let readme = ScaffoldPreview.File(path: "README.md", content: "first", base: "first", editable: true)
        let license = ScaffoldPreview.File(path: "LICENSE", content: "original", base: "license", editable: true)
        preview.setFiles([readme, license], for: input)
        try preview.saveProject(file: license, content: "local license", for: input)
        try preview.setEditorOpen(true)
        XCTAssertFalse(preview.canCreate)
        try preview.saveProject(file: readme, content: "first with my changes", for: input)
        try preview.setEditorOpen(false)
        XCTAssertTrue(preview.canCreate)

        preview.answers["name"] = "second"
        let second = try XCTUnwrap(preview.request)
        let newReadme = ScaffoldPreview.File(path: "README.md", content: "second", base: "second", editable: true)
        preview.setFiles([newReadme, license], for: second)
        XCTAssertFalse(preview.canCreate)
        XCTAssertTrue(preview.editConflict?.contains("README.md") == true)
        XCTAssertEqual(preview.selectedFile?.content, "second")
        XCTAssertEqual(preview.selectedFile?.conflictingEdit, "first with my changes")
        XCTAssertThrowsError(try preview.saveProject(file: readme, content: "old", for: input))
        let editor = ScaffoldEditor()
        editor.open(.project, file: try XCTUnwrap(preview.selectedFile), source: preview)
        XCTAssertEqual(editor.draft?.text, "first with my changes")
        XCTAssertTrue(editor.draft?.canSave == true)
        editor.dismiss()
        try preview.discardConflictingEdits()
        XCTAssertTrue(preview.canCreate)
        XCTAssertEqual(preview.files.filter(\.isEdited).map(\.content), ["local license"])
    }

    private func disposableCanonPath() throws -> String {
        let env = ProcessInfo.processInfo.environment
        guard env["GREAT_GUI_TEST_SCAFFOLD_EDITS"] == "1", let canonPath = env["DS_CANON"],
              FileManager.default.fileExists(atPath: canonPath + "/.great-gui-edit-test") else {
            throw XCTSkip("Requires a disposable DS_CANON clone with .great-gui-edit-test and GREAT_GUI_TEST_SCAFFOLD_EDITS=1.")
        }
        return canonPath
    }

    @MainActor
    func testLocalTemplateAndProjectEditsHaveSeparateDestinations() async throws {
        let importRoot = try disposableCanonPath()
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: parent) }
        let workspace = ProjectWorkspace(wikiRoot: parent.appending(path: "Notes"))
        XCTAssertNotEqual(workspace.root.path, importRoot)
        let canonPath = workspace.root.path
        let preview = ScaffoldPreview(workspace: workspace)
        await preview.loadCatalog()
        preview.selectedID = "python-cli"
        preview.answers = ["name": "first-example", "purpose": "Collect examples.", "owner": "Example team"]
        let input = try XCTUnwrap(preview.request)
        await preview.preview(input)
        let testFile = try XCTUnwrap(preview.files.first { $0.path == "tests/test_cli.py" }, preview.error ?? "")
        let sourceFile = try XCTUnwrap(preview.files.first { $0.path == "src/first_example/cli.py" })
        let raw = try XCTUnwrap(sourceFile.template)
        let templates = URL(fileURLWithPath: canonPath).appendingPathComponent("scaffolds/python-cli/files")
        let projectOnly = "\n# Project-only " + UUID().uuidString + "\n"
        let shared = "\n# Shared " + UUID().uuidString
        try preview.saveProject(file: testFile, content: testFile.content + projectOnly, for: input)
        try await preview.saveTemplate(file: sourceFile, content: raw.content + shared + " {{name}}\n", for: input)
        let updated = try XCTUnwrap(preview.request)
        XCTAssertEqual(updated.scaffold.version, input.scaffold.version + 1)
        XCTAssertNotEqual(updated.scaffold.hash, input.scaffold.hash)
        XCTAssertEqual(try String(contentsOf: templates.appendingPathComponent(raw.path), encoding: .utf8),
                       raw.content + shared + " {{name}}\n")
        let rawTest = try XCTUnwrap(testFile.template)
        XCTAssertEqual(try String(contentsOf: templates.appendingPathComponent(rawTest.path), encoding: .utf8), rawTest.content)
        await preview.preview(updated)
        XCTAssertTrue(preview.canCreate, preview.editConflict ?? preview.error ?? "")
        await preview.create(updated, in: parent)
        XCTAssertTrue(preview.creation?.note.ok == true, preview.creation?.note.fix ?? "")
        let folder = parent.appendingPathComponent("first-example")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(testFile.path), encoding: .utf8),
                       testFile.content + projectOnly)
        XCTAssertTrue(try String(contentsOf: folder.appendingPathComponent(sourceFile.path), encoding: .utf8)
            .hasSuffix(shared + " first-example\n"))

        preview.answers = ["name": "next-example", "purpose": "Another example.", "owner": "Example team"]
        await preview.preview(try XCTUnwrap(preview.request))
        XCTAssertTrue(try XCTUnwrap(preview.files.first { $0.path == "src/next_example/cli.py" })
            .content.hasSuffix(shared + " next-example\n"))
        XCTAssertFalse(try XCTUnwrap(preview.files.first { $0.path == testFile.path }).content.contains(projectOnly))
    }

    @MainActor
    func testEditingImmediatelyHidesPreviousFilesAndLateReplies() throws {
        let preview = ScaffoldPreview()
        preview.setCatalog(.init(scaffolds: [.init(id: "one", version: 2, hash: "abc", title: "One")],
                                 questions: [.init(key: "name", label: "Name", example: "first", default: nil)]))
        let first = try XCTUnwrap(preview.request)
        XCTAssertEqual(first.answers, ["name": "first"])
        let files = [ScaffoldPreview.File(path: "src/first/app.py", content: "pass"),
                     ScaffoldPreview.File(path: "README.md", content: "# first")]
        preview.setFiles(files, for: first)
        XCTAssertEqual(preview.selectedFile?.path, "README.md")
        preview.selectedPath = "src/first/app.py"
        XCTAssertEqual(preview.selectedFile?.content, "pass")
        preview.answers["name"] = "second"
        XCTAssertTrue(preview.files.isEmpty)
        preview.setFiles(files, for: first)
        XCTAssertNil(preview.selectedFile)
        XCTAssertFalse(preview.ready)
        XCTAssertFalse(preview.canCreate)
        let second = try XCTUnwrap(preview.request)
        preview.setFiles([.init(path: "src/second/app.py", content: "new")], for: second)
        XCTAssertEqual(preview.selectedFile?.content, "new")
        XCTAssertTrue(preview.canCreate)
        XCTAssertEqual(ScaffoldScreen.rows(for: preview.files).map(\.name), ["src", "second", "app.py"])
    }

    @MainActor
    func testInstalledPreviewRendersEditedPythonProject() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_SCAFFOLD_PREVIEW"] == "1" else {
            throw XCTSkip("Set GREAT_GUI_TEST_SCAFFOLD_PREVIEW=1 for the local ds-next integration test.")
        }
        let preview = ScaffoldPreview()
        await preview.loadCatalog()
        XCTAssertNil(preview.catalogError)
        preview.selectedID = "python-cli"
        preview.answers = ["name": "sample-project", "purpose": "Summarize reports.", "owner": "Example team"]
        let request = try XCTUnwrap(preview.request)
        await preview.preview(request)
        XCTAssertNil(preview.error)
        XCTAssertTrue(preview.files.contains { $0.path == "src/sample_project/cli.py" })
        XCTAssertTrue(try XCTUnwrap(preview.selectedFile).content.contains("Summarize reports."))
    }

    func testCreationReportsIncompleteAndRejectsInconsistentResults() throws {
        let input = ScaffoldPreview.Request(scaffold: .init(id: "one", version: 1, hash: "abc"),
                                            answers: ["name": "demo"])
        let destination = URL(fileURLWithPath: "/tmp/demo", isDirectory: true)
        func result(_ state: String, _ status: Int32, path: String = "/tmp/demo") throws -> AppModel.Note {
            let body: [String: Any] = ["op": "create", "contract": 1, "ok": false, "state": state, "path": path,
                                       "error": ["message": "Setup stopped.", "recovery": "Inspect the folder."]]
            return try ScaffoldCommand.creationNote(line: JSONSerialization.data(withJSONObject: body),
                                                    status: status, input: input, destination: destination)
        }
        XCTAssertEqual(try result("committed", 1).text, "Project committed with a setup issue")
        XCTAssertTrue(try result("partial", 1).fix.contains("Inspect the folder."))
        XCTAssertThrowsError(try result("complete", 0))
        XCTAssertThrowsError(try result("none", 0))
        XCTAssertThrowsError(try result("none", 2, path: "/tmp/another-project"))
    }

    @MainActor
    func testCreateFromInstalledPreviewAndRefuseExistingProject() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_SCAFFOLD_CREATE"] == "1" else {
            throw XCTSkip("Set GREAT_GUI_TEST_SCAFFOLD_CREATE=1 for the local project creation test.")
        }
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent("scaffold test " + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: parent) }
        let preview = ScaffoldPreview()
        await preview.loadCatalog()
        preview.selectedID = "python-cli"
        preview.answers = ["name": "sample-project", "purpose": "Summarize reports.", "owner": "Example team"]
        let input = try XCTUnwrap(preview.request)
        await preview.preview(input)
        XCTAssertTrue(preview.canCreate, preview.error ?? "")
        let project = parent.appendingPathComponent("sample-project", isDirectory: true)

        preview.answers["purpose"] = "Changed."
        await preview.create(input, in: parent)
        XCTAssertFalse(fm.fileExists(atPath: project.path))
        preview.answers = input.answers
        await preview.create(input, in: parent)
        let created = try XCTUnwrap(preview.creation)
        XCTAssertTrue(created.note.ok, created.note.fix)
        XCTAssertEqual(created.destination, project)
        XCTAssertTrue(fm.fileExists(atPath: project.appendingPathComponent(".git/refs/heads/main").path))
        for file in preview.files {
            let actual = try Data(contentsOf: project.appendingPathComponent(file.path))
            XCTAssertEqual(actual, Data(file.content.utf8), file.path)
        }

        let readme = project.appendingPathComponent("README.md")
        try Data("User edit".utf8).write(to: readme)
        await preview.create(input, in: parent)
        XCTAssertEqual(preview.creation?.note.text, "Project wasn’t created")
        XCTAssertTrue(preview.creation?.note.fix.contains("already exists") == true)
        XCTAssertEqual(try String(contentsOf: readme, encoding: .utf8), "User edit")
    }
}
