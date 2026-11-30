import AppKit
import SwiftUI
import XCTest
@testable import GreatGUI

/// The .command launcher copies the canon first. Closing the window finishes the replay.
@MainActor
final class ScaffoldEditorDemo: XCTestCase {
    func testReplay() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let root = env["GREAT_GUI_SCAFFOLD_REPLAY"] else {
            throw XCTSkip("Run scripts/scaffold-editor-demo.command for the interactive replay.")
        }
        let replay = URL(fileURLWithPath: root).resolvingSymlinksInPath()
        let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        guard replay.deletingLastPathComponent().path == temp.path,
              replay.lastPathComponent.hasPrefix("great-gui-scaffold-editor."),
              env["DS_CANON"] == root + "/canon" else {
            XCTFail("Launch the replay with a disposable canon in the temporary directory.")
            return
        }
        let model = try Snapshot.model(registry: "")
        let preview = model.scaffoldPreview
        await preview.loadCatalog()
        preview.selectedID = "python-cli"
        preview.answers["name"] = "sample-project"
        preview.answers["purpose"] = "Summarize reports"
        preview.answers["owner"] = "Example team"
        await preview.preview(try XCTUnwrap(preview.request, preview.catalogError ?? "Missing Python CLI scaffold"))
        let path = "src/sample_project/cli.py"
        let editor = ScaffoldEditor()
        let original = try XCTUnwrap(preview.files.first { $0.path == path }, preview.error ?? path)
        editor.open(.template, file: original, source: preview)
        let source = try XCTUnwrap(editor.draft)
        source.text = "# {{name}} command-line entry point\n" + source.text
        await editor.save()
        XCTAssertNil(editor.draft, source.error ?? "Couldn’t save the template")
        await preview.preview(try XCTUnwrap(preview.request))
        let rendered = try XCTUnwrap(preview.files.first { $0.path == path })
        XCTAssertTrue(rendered.content.hasPrefix("# sample-project command-line entry point\n"))
        editor.open(.project, file: rendered, source: preview)
        let project = try XCTUnwrap(editor.draft)
        project.text = "# Monthly report CLI\n" + project.text
        await editor.save()
        preview.selectedPath = path
        XCTAssertTrue(preview.selectedFile?.isEdited == true, project.error ?? "Couldn’t apply the project edit")

        editor.addFile(source: preview)
        let addTemplate = try XCTUnwrap(editor.draft)
        addTemplate.scope = .template
        addTemplate.newPath = "docs/usage.md"
        addTemplate.text = "# Using {{name}}\n"
        await editor.save()
        XCTAssertNil(editor.draft, addTemplate.error ?? "Couldn’t add the template")
        await preview.preview(try XCTUnwrap(preview.request))
        XCTAssertEqual(preview.files.first { $0.path == "docs/usage.md" }?.content, "# Using sample-project\n")

        editor.addFile(source: preview)
        let addProject = try XCTUnwrap(editor.draft)
        addProject.newPath = "docs/report.md"
        addProject.text = "# Monthly report\n"
        await editor.save()
        XCTAssertNil(editor.draft, addProject.error ?? "Couldn’t add the project file")
        let ci = try XCTUnwrap(preview.files.first { $0.path == ".gitlab-ci.yml" })
        editor.removeFile(ci, source: preview)
        let removal = try XCTUnwrap(editor.draft)
        await editor.save()
        XCTAssertNil(editor.draft, removal.error ?? "Couldn’t remove the CI file from this project")
        let testFile = try XCTUnwrap(preview.files.first { $0.path == "tests/test_cli.py" })
        editor.removeFile(testFile, source: preview)
        let removeTemplate = try XCTUnwrap(editor.draft)
        removeTemplate.scope = .template
        await editor.save()
        XCTAssertNil(editor.draft, removeTemplate.error ?? "Couldn’t remove the test template")
        await preview.preview(try XCTUnwrap(preview.request))
        XCTAssertFalse(preview.files.contains { $0.path == ci.path || $0.path == testFile.path })
        XCTAssertEqual(preview.files.first { $0.path == addProject.newPath }?.content, addProject.text)
        let usage = try XCTUnwrap(preview.files.first { $0.path == "docs/usage.md" })
        editor.moveFile(usage, source: preview)
        let moveTemplate = try XCTUnwrap(editor.draft)
        moveTemplate.scope = .template
        moveTemplate.newPath = "docs/start-here.md"
        await editor.save()
        XCTAssertNil(editor.draft, moveTemplate.error ?? "Couldn’t rename the reusable template")
        await preview.preview(try XCTUnwrap(preview.request))
        let renamed = try XCTUnwrap(preview.files.first { $0.path == "docs/start-here.md" })
        XCTAssertEqual(renamed.template?.content, addTemplate.text)
        XCTAssertFalse(preview.files.contains { $0.path == usage.path })
        editor.moveFile(renamed, source: preview)
        let moveProject = try XCTUnwrap(editor.draft)
        moveProject.newPath = "guides/getting-started.md"
        await editor.save()
        XCTAssertNil(editor.draft, moveProject.error ?? "Couldn’t move the file in this project")
        XCTAssertEqual(preview.selectedFile?.path, moveProject.newPath)
        XCTAssertEqual(preview.selectedFile?.movedFrom, renamed.path)
        XCTAssertEqual(preview.selectedFile?.content, "# Using sample-project\n")
        XCTAssertFalse(preview.files.contains { $0.path == renamed.path })

        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Snapshot.size),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Scaffold editor demo · Disposable canon"
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: ScaffoldScreen().environment(model))
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate()
        if let path = env["GREAT_GUI_SCAFFOLD_REPLAY_PNG"] {
            try await Task.sleep(for: .milliseconds(250))
            window.displayIfNeeded()
            let view = try XCTUnwrap(window.contentView?.superview ?? window.contentView)
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: path), options: .atomic)
            if env["GREAT_GUI_SCAFFOLD_REPLAY_SNAPSHOT_ONLY"] == "1" {
                window.close()
                return
            }
        }
        while window.isVisible {
            // xctest supplies a run loop but has no NSApplication event loop of its own.
            while let event = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                app.sendEvent(event)
            }
            app.updateWindows()
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}
