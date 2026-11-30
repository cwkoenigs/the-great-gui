import XCTest
@testable import GreatGUI

@MainActor
final class ScaffoldEditorTests: XCTestCase {
    private final class Source: ScaffoldFileEditing {
        let editRequest: ScaffoldPreview.Request? = .init(scaffold: .init(id: "python-cli", version: 1, hash: "abc"),
                                                         answers: ["name": "example"])
        let editingAvailable = true
        var fileStructureAvailable = true
        var fileMovesAvailable = true
        let editConflict: String? = nil
        var locked = false
        var refuse = false
        var savedProject: String?
        var savedTemplate: String?
        var addedPath: String?
        var removedProject: String?
        var removedTemplate: String?
        var projectMove: [String]?
        var templateMove: [String]?

        func setEditorOpen(_ open: Bool) throws { locked = open }
        func discardConflictingEdits() throws {}
        func saveProject(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) throws {
            savedProject = content
        }
        func saveTemplate(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) async throws {
            if refuse { throw DocsBuild.Failure(message: "Changed on disk.") }
            savedTemplate = content
        }
        func addProject(path: String, content: String, for input: ScaffoldPreview.Request) async throws {
            addedPath = path
            savedProject = content
        }
        func addTemplate(path: String, content: String, for input: ScaffoldPreview.Request) async throws {
            if refuse { throw DocsBuild.Failure(message: "Path already exists.") }
            addedPath = path
            savedTemplate = content
        }
        func removeProject(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) throws { removedProject = file.path }
        func removeTemplate(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) async throws {
            removedTemplate = file.template?.path
        }
        func moveProject(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws {
            projectMove = [file.path, path]
        }
        func moveTemplate(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws {
            if refuse { throw DocsBuild.Failure(message: "The destination already exists.") }
            templateMove = [try XCTUnwrap(file.template).path, path]
        }
    }

    private let file = ScaffoldPreview.File(path: "example.py", content: "name = 'example'", base: "rendered",
                                             editable: true, template: .init(path: "files/__package__.py", base: "source",
                                                                             content: "name = '{{name}}'"))

    func testProjectDraftUsesRenderedContentAndOnlyAppliesOnSave() async throws {
        let editor = ScaffoldEditor(), source = Source()
        editor.open(.project, file: file, source: source)
        let first = try XCTUnwrap(editor.draft)
        XCTAssertEqual(first.text, file.content)
        XCTAssertTrue(source.locked)
        first.text = "discarded"
        editor.dismiss()
        XCTAssertFalse(source.locked)
        XCTAssertNil(source.savedProject)
        editor.open(.project, file: file, source: source)
        editor.draft?.text = "project only"
        await editor.save()
        XCTAssertEqual(source.savedProject, "project only")
        XCTAssertNil(source.savedTemplate)
        XCTAssertNil(editor.draft)
        XCTAssertFalse(source.locked)
    }

    func testTemplateDraftKeepsPlaceholdersAndSurvivesRefusedSave() async throws {
        let editor = ScaffoldEditor(), source = Source()
        editor.open(.template, file: file, source: source)
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertEqual(draft.text, file.template?.content)
        XCTAssertEqual(draft.path, file.template?.path)
        draft.text += "\n# new"
        source.refuse = true
        await editor.save()
        XCTAssertEqual(editor.draft?.error, "Changed on disk.")
        XCTAssertTrue(source.locked)
        XCTAssertEqual(editor.draft?.text, "name = '{{name}}'\n# new")
        source.refuse = false
        await editor.save()
        XCTAssertNil(source.savedProject)
        XCTAssertEqual(source.savedTemplate, draft.text)
        XCTAssertFalse(source.locked)
    }

    func testAddRequiresPathAllowsEmptyContentsAndKeepsFailedTemplateDraft() async throws {
        let editor = ScaffoldEditor(), source = Source()
        editor.addFile(source: source)
        let project = try XCTUnwrap(editor.draft)
        XCTAssertFalse(project.canSave)
        project.newPath = "docs/notes.md"
        XCTAssertTrue(project.canSave)
        await editor.save()
        XCTAssertEqual(source.addedPath, "docs/notes.md")
        XCTAssertEqual(source.savedProject, "")
        editor.addFile(source: source)
        let template = try XCTUnwrap(editor.draft)
        template.scope = .template
        template.newPath = "src/__package__/report.py"
        template.text = "# {{name}} report"
        source.refuse = true
        await editor.save()
        XCTAssertEqual(editor.draft?.error, "Path already exists.")
        XCTAssertTrue(source.locked)
        source.refuse = false
        await editor.save()
        XCTAssertEqual(source.addedPath, "src/__package__/report.py")
        XCTAssertEqual(source.savedTemplate, "# {{name}} report")
        XCTAssertFalse(source.locked)
    }

    func testRemoveWaitsForExplicitConfirmationAndNamesTheChosenScope() async throws {
        let editor = ScaffoldEditor(), source = Source()
        var removable = file
        removable.removable = true
        editor.removeFile(removable, source: source)
        XCTAssertEqual(editor.draft?.saveTitle, "Remove from this project")
        editor.dismiss()
        XCTAssertNil(source.removedProject)
        editor.removeFile(removable, source: source)
        let template = try XCTUnwrap(editor.draft)
        template.scope = .template
        XCTAssertEqual(template.saveTitle, "Remove from scaffold")
        XCTAssertEqual(template.path, file.template?.path)
        await editor.save()
        XCTAssertEqual(source.removedTemplate, file.template?.path)
        XCTAssertNil(source.removedProject)
        editor.removeFile(removable, source: source)
        await editor.save()
        XCTAssertEqual(source.removedProject, file.path)
    }

    func testStructuralActionsRequireSupportAndProtectedFilesCannotBeRemoved() {
        let editor = ScaffoldEditor(), source = Source()
        editor.removeFile(file, source: source)
        XCTAssertNil(editor.draft)
        source.fileStructureAvailable = false
        editor.addFile(source: source)
        XCTAssertNil(editor.draft)
        XCTAssertFalse(source.locked)
    }

    func testMoveSwitchesBetweenRenderedAndRawDestinationsAndRetainsRefusedDraft() async throws {
        let editor = ScaffoldEditor(), source = Source()
        var movable = file
        movable.removable = true
        editor.moveFile(movable, source: source)
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertEqual(draft.newPath, file.path)
        XCTAssertFalse(draft.changed)
        XCTAssertFalse(draft.canSave)
        draft.newPath = "renamed.py"
        XCTAssertEqual(draft.saveTitle, "Rename in this project")
        draft.newPath = "src/example.py"
        XCTAssertEqual(draft.saveTitle, "Move in this project")
        draft.scope = .template
        XCTAssertEqual(draft.path, file.template?.path)
        XCTAssertEqual(draft.newPath, file.template?.path)
        XCTAssertFalse(draft.canSave)
        draft.newPath = "lib/__package__.py"
        draft.scope = .project
        XCTAssertEqual(draft.newPath, "src/example.py")
        draft.scope = .template
        XCTAssertEqual(draft.newPath, "lib/__package__.py")
        source.refuse = true
        await editor.save()
        XCTAssertEqual(editor.draft?.error, "The destination already exists.")
        XCTAssertEqual(editor.draft?.newPath, "lib/__package__.py")
        XCTAssertTrue(source.locked)
        source.refuse = false
        await editor.save()
        XCTAssertEqual(source.templateMove, [try XCTUnwrap(file.template).path, "lib/__package__.py"])
        XCTAssertNil(source.projectMove)
        XCTAssertFalse(source.locked)
        editor.moveFile(movable, source: source)
        editor.draft?.newPath = "notes/example.py"
        await editor.save()
        XCTAssertEqual(source.projectMove, [file.path, "notes/example.py"])
    }

    func testMoveRequiresACapablePreviewAndAMovableFile() {
        let editor = ScaffoldEditor(), source = Source()
        editor.moveFile(file, source: source)
        XCTAssertNil(editor.draft)
        var movable = file
        movable.removable = true
        source.fileMovesAvailable = false
        editor.moveFile(movable, source: source)
        XCTAssertNil(editor.draft)
        XCTAssertFalse(source.locked)
    }
}
