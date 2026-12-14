import AppKit
import Foundation
import XCTest
@testable import GreatGUI

@MainActor
final class WikiTests: XCTestCase {
    private func temporaryVault() -> WikiVault {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return WikiVault(root: url)
    }

    func testReadProjectPagesAlongsidePersonalNotes() async throws {
        let vault = temporaryVault()
        let library = WikiLibrary(root: vault.root)
        let overview = "Project / garden"
        let article = overview + " / Docs / README.md"
        var body = "Parsley needs sun."
        library.readProject = { project in
            XCTAssertEqual(project, "garden")
            return [.init(title: overview, body: "[[\(article)]]", project: project),
                    .init(title: article, body: body, project: project)]
        }
        library.reload()
        library.startNew("Planting", body: "[[\(article)]]")
        library.save()
        await library.mountProject("garden")
        XCTAssertEqual(library.selection, overview)
        library.search = "parsley"
        XCTAssertEqual(library.matches.map(\.title), [article])
        library.open(article)
        library.edit()
        XCTAssertFalse(library.editing)
        XCTAssertEqual(Set(library.state?.backlinks(to: article).map(\.title) ?? []), Set(["Planting", overview]))
        body = "The checkout changed."
        await library.mountProject("garden", target: article)
        XCTAssertEqual(library.selectedPage?.body, body)
        XCTAssertNil(try vault.load().page(article))
        library.unmountProject()
        XCTAssertEqual(library.state?.pages.map(\.title), ["Planting"])
    }

    func testEditorLinksSearchExternalEditsAndReload() throws {
        let vault = temporaryVault()
        let library = WikiLibrary(root: vault.root)
        library.reload()
        library.startNew("Daily log", body: "Planted parsley. [[Garden|Go to garden]] and [[garden#Beds]]. Ignore `[[syntax]]`.\n```\n[[example]]\n```")
        library.save()
        library.open("Garden")
        XCTAssertTrue(library.editing)
        library.draft = "A sunny spot."
        library.save()
        XCTAssertEqual(library.state?.backlinks(to: "Garden").map(\.title), ["Daily log"])
        XCTAssertEqual(library.state?.page("Daily log")?.links, ["Garden"])
        library.search = "PARSLEY planted"
        XCTAssertEqual(library.matches.map(\.title), ["Daily log"])
        library.edit()
        library.draft = "My unsaved revision"
        try "An external revision".write(to: vault.root.appending(path: "wiki/Garden.md"), atomically: true, encoding: .utf8)
        library.reload()
        library.save()
        XCTAssertTrue(library.editing)
        XCTAssertEqual(library.draft, "My unsaved revision")
        XCTAssertTrue(library.error.contains("changed on disk"))
        XCTAssertEqual(try vault.load().page("Garden")?.body, "An external revision")
        library.cancelEdit()
        let disk = try vault.load()
        XCTAssertTrue(disk.index.contains("[[Daily log]]"))
        XCTAssertTrue(disk.log.contains("create | Garden"))
        XCTAssertTrue(WikiAssistant.structuralReview(disk).contains { $0.contains("No backlinks to [[Daily log]]") })
    }

    func testFileRowsAndSearchOpenTheVaultDocuments() async throws {
        let vault = temporaryVault()
        let library = WikiLibrary(root: vault.root)
        library.reload()
        XCTAssertEqual(library.selectedFile, .index)
        library.startNew("Planting", body: "Parsley needs sun.")
        library.save()
        library.readProject = { _ in [.init(title: "Project / garden", body: "Mounted only", project: "garden")] }
        await library.mountProject("garden")
        XCTAssertTrue(try XCTUnwrap(library.state).index.contains("Project / garden"))
        for file in WikiLibrary.File.allCases {
            library.search = file.rawValue.uppercased()
            library.openSearchResult()
            library.reload()
            XCTAssertEqual(library.selectedFile, file)
            XCTAssertNil(library.selectedPage)
            XCTAssertEqual(library.contents(of: file), try String(contentsOf: vault.root.appending(path: file.path), encoding: .utf8))
        }
        library.editSchema()
        library.schemaDraft = "# Personal conventions"
        library.openFile(.log)
        XCTAssertEqual(library.selectedFile, .schema)
        library.saveSchema()
        XCTAssertEqual(library.contents(of: .schema), "# Personal conventions")
        library.open("log")
        XCTAssertEqual(library.selectedFile, .log)
        library.open("Planting")
        XCTAssertEqual(library.selectedPage?.title, "Planting")
        XCTAssertNil(library.selectedFile)
    }

    func testOriginalsAreNeverOverwrittenAndGeneratedPathsStayInsideVault() throws {
        let vault = temporaryVault()
        let state = try vault.load()
        let original = vault.root.appending(path: "Evidence.md")
        let bytes = Data("A local source".utf8)
        try bytes.write(to: original)
        XCTAssertEqual(try vault.importSource(original), "Evidence.md")
        try Data("A different source".utf8).write(to: original)
        XCTAssertThrowsError(try vault.importSource(original))
        XCTAssertEqual(try Data(contentsOf: vault.sourceURL("Evidence.md")), bytes)
        XCTAssertThrowsError(try vault.sourceURL("../Evidence.md"))
        XCTAssertThrowsError(try vault.commit([.init(title: "../escape", body: "x")], basedOn: state, operation: "create", detail: "x"))
        XCTAssertThrowsError(try vault.commit([.init(title: "LOG", body: "x")], basedOn: state, operation: "create", detail: "x"))
        let link = vault.root.appending(path: "wiki/Shortcut.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        XCTAssertThrowsError(try vault.load())
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "A different source")
    }

    func testInterruptedIngestCompletesOnceOnNextOpen() throws {
        let vault = temporaryVault()
        let base = try vault.load()
        let change = WikiVault.Change(title: "Example", before: nil, after: "A saved fact")
        let log = WikiVault.Change(title: "log", before: base.log, after: base.log + "\ningest | Example\n")
        try JSONEncoder().encode([change, log]).write(to: vault.root.appending(path: ".pending.json"))
        try change.after.write(to: vault.root.appending(path: "wiki/Example.md"), atomically: true, encoding: .utf8)
        let recovered = try vault.load()
        XCTAssertEqual(recovered.page("Example")?.body, change.after)
        XCTAssertEqual(recovered.log, log.after)
        XCTAssertEqual(try vault.load(), recovered)
    }

    func testOverviewRetainsEarlierSourcesAndUserText() throws {
        let first = WikiAssistant.updatedOverview(nil, synthesis: "First conclusion.", source: "Source - first.txt")
        let annotated = WikiPage(title: first.title, body: first.body + "\n\n## My notes\nKeep this observation.")
        let revised = WikiAssistant.updatedOverview(annotated, synthesis: "Updated conclusion.", source: "Source - second.txt")
        XCTAssertTrue(revised.body.contains("Updated conclusion."))
        XCTAssertFalse(revised.body.contains("First conclusion."))
        XCTAssertTrue(revised.body.contains("Keep this observation."))
        XCTAssertEqual(revised.links, ["Source - second.txt", "Source - first.txt"])
    }

    func testIndexTypesMetadataAndMountedCatalog() async throws {
        let vault = temporaryVault()
        let state = try vault.load()
        let evergreen = WikiPage(title: "Bed map", body: WikiPage.metadata(.entity) + "# Bed map\n\nGarden bed placement.")
        let note = WikiPage(title: "Journal", body: "---\ntags: [garden]\n---\nFirst season.")
        try vault.commit([evergreen, note], basedOn: state, operation: "create", detail: "Garden")
        let index = try vault.load().index
        let rows = WikiCatalog.entries(index)
        XCTAssertEqual(rows.map(\.category), ["Entities", "Notes"])
        XCTAssertEqual(rows.map(\.summary), ["Garden bed placement.", "First season."])
        let library = WikiLibrary(root: vault.root)
        library.readProject = { _ in [.init(title: "Project / Example", body: "Example overview.", project: "Example")] }
        await library.mountProject("Example")
        XCTAssertTrue(try XCTUnwrap(library.state).index.contains("## Project documents"))
        XCTAssertEqual(try vault.load().index, index)
    }

    func testReviewFindsUnlinkedMentionsAndDoesNotMatchSubstrings() throws {
        let vault = temporaryVault()
        let state = try vault.load()
        try vault.commit([.init(title: "Basil", body: "A herb"), .init(title: "Journal", body: "Planted basil."),
                          .init(title: "Other", body: "A basilisk.")], basedOn: state, operation: "create", detail: "Notes")
        let issues = WikiAssistant.structuralReview(try vault.load())
        XCTAssertTrue(issues.contains("[[Journal]] mentions [[Basil]] without linking to it."))
        XCTAssertFalse(issues.contains { $0.contains("[[Other]] mentions") })
    }

    func testGitRevisionsContainOnlyWikiLayersAndPreserveHistory() throws {
        let vault = temporaryVault()
        var state = try vault.load()
        XCTAssertEqual(try vault.revisions(), "No revisions saved.")
        let projects = vault.root.appending(path: "Projects")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: false)
        try "out of scope".write(to: projects.appending(path: "example.txt"), atomically: true, encoding: .utf8)
        let raw = vault.root.appending(path: "Field record.txt")
        try "Original".write(to: raw, atomically: true, encoding: .utf8)
        _ = try vault.importSource(raw)
        try vault.commit([.init(title: "Basil", body: "First claim.")], basedOn: state, operation: "create", detail: "Basil")
        let initial = try vault.revisions(saving: "First review")
        XCTAssertTrue(initial.contains("First review"))
        XCTAssertEqual(try vault.revisions(saving: "Identical content"), initial)
        state = try vault.load()
        try vault.commit([.init(title: "Basil", body: "Revised.")], basedOn: state, operation: "edit", detail: "Basil")
        let log = try vault.revisions(saving: "Second review")
        XCTAssertEqual(log.components(separatedBy: "\n").count, 2)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["--git-dir=" + vault.root.appending(path: ".history.git").path, "ls-tree", "-r", "--name-only", "HEAD~1"]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let paths = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(Set(paths.components(separatedBy: "\n").filter { !$0.isEmpty }),
                       Set(["SCHEMA.md", "raw/Field record.txt", "wiki/Basil.md", "wiki/index.md", "wiki/log.md"]))
    }

    func testLocalAttachmentReferencesAreConfinedToImportedImages() throws {
        let markdown = """
        ![A plot](assets/Field%20plot.png)
        ![[raw/assets/Second.png|Second image]]
        ![Other](https://example.invalid/assets/Forbidden.png)
        ![Outside](assets/../Private.png)
        ![Encoded](assets/%2e%2e%2fOutside.png)
        """
        XCTAssertEqual(WikiSource.attachmentNames(in: markdown), Set(["Field plot.png", "Second.png"]))
        let vault = temporaryVault()
        _ = try vault.load()
        let file = vault.root.appending(path: "Sample.md")
        try markdown.write(to: file, atomically: true, encoding: .utf8)
        _ = try vault.importSource(file)
        XCTAssertEqual(try vault.sourceText("Sample.md"), markdown)
    }

    func testReferencedImageIsReadLocallyAndChangedEvidenceStopsFiling() throws {
        let vault = temporaryVault()
        _ = try vault.load()
        let image = NSImage(size: NSSize(width: 900, height: 180), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black]
            ("PLOT DELTA   24 GRAMS" as NSString).draw(at: NSPoint(x: 40, y: 55), withAttributes: attributes)
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        let imageURL = vault.root.appending(path: "Tray.png")
        try png.write(to: imageURL)
        _ = try vault.importSource(imageURL, attachment: true)
        XCTAssertThrowsError(try vault.importSource(imageURL, attachment: true))
        let source = vault.root.appending(path: "Notebook.md")
        try "Tray label: ![label](assets/Tray.png)".write(to: source, atomically: true, encoding: .utf8)
        _ = try vault.importSource(source)
        let original = try vault.sourceText("Notebook.md")
        XCTAssertTrue(original.contains("24"), original)
        let base = try vault.load()
        XCTAssertEqual(base.sources, ["Notebook.md"])
        try "Edited in a different app".write(to: vault.sourceURL("Notebook.md"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try vault.commit([.init(title: "Tray", body: "24 grams")], basedOn: base, operation: "ingest",
                                              detail: "Notebook.md", reviewedSource: ("Notebook.md", original)))
        XCTAssertEqual(try vault.load().pages, [])
        XCTAssertEqual(try vault.load().log, base.log)
    }

    func testLiveCatalogSelectionAndAnswerFormats() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_LOCAL_MODEL"] == "1" else {
            throw XCTSkip("Requires the installed on-device model.")
        }
        if let reason = WikiAssistant.unavailableReason { XCTFail(reason); return }
        let vault = temporaryVault()
        let pages = (1...6).map { WikiPage(title: "Trial " + String($0),
            body: "The measured height in trial " + String($0) + " was " + String($0 * 11) + " cm.") }
        try vault.commit(pages, basedOn: vault.load(), operation: "create", detail: "Trials")
        var state = try vault.load()
        // This body has a matching phrase and a conflicting value, but is outside the chosen catalog.
        state.pages.append(.init(title: "Unlisted", body: "The measured height in trial 6 was 999 cm."))
        let list = try await WikiAssistant.answer("Give each measured height from Trial 1, Trial 2, Trial 3, Trial 4, Trial 5 and Trial 6.", state: state, format: .comparison)
        XCTAssertEqual(Set(WikiLinks.targets(in: list)), Set(pages.map(\.title)), list)
        for value in [11, 22, 33, 44, 55, 66] { XCTAssertTrue(list.contains(String(value)), list) }
        state.index = WikiCatalog.markdown([pages[5]])
        for format in [WikiAssistant.AnswerFormat.slides, .chart, .canvas] {
            let result = try await WikiAssistant.answer("Show the measured height from Trial 6 in cm.", state: state, format: format)
            XCTAssertEqual(WikiLinks.targets(in: result), ["Trial 6"], result)
            XCTAssertTrue(result.contains("66"), result)
            XCTAssertTrue(result.hasPrefix(format == .slides ? "---\nmarp: true" : format == .chart ? "<!-- wiki-chart -->" : "<!-- wiki-canvas -->"), result)
        }
    }

    func testLiveAppleChatUsesThePageAndRemembersAFollowUp() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_LOCAL_MODEL"] == "1" else { throw XCTSkip("Requires the installed on-device model.") }
        let library = WikiLibrary(root: temporaryVault().root)
        library.reload()
        library.startNew("Field trial", body: "The fern was 27 cm tall.")
        library.save()
        let state = try XCTUnwrap(library.state)
        let chat = library.assistant
        chat.draft = "How tall was the fern on this page? Give the number and unit."
        await chat.send(state: state, page: library.selectedPage)
        XCTAssertTrue(try XCTUnwrap(chat.turns.last, chat.error).reply.contains("27"))
        chat.visible = false
        chat.provider = .cli(.codex)
        chat.visible = true
        chat.provider = .apple
        chat.draft = "Repeat the measurement you just gave me."
        // No pages supplied on this turn: the answer must come from the actual exchange.
        await chat.send(state: WikiSnapshot(pages: [], sources: [], schema: state.schema, index: "", log: ""), page: nil)
        XCTAssertEqual(chat.turns.count, 2, chat.error)
        let reply = try XCTUnwrap(chat.turns.last).reply
        XCTAssertTrue(reply.contains("27"), reply)
        library.startNew("Filed reply", body: reply)
        library.save()
        chat.newChat()
        XCTAssertTrue(chat.turns.isEmpty)
        XCTAssertEqual(try library.vault.load().page("Filed reply")?.body, reply)
    }

    func testLiveIngestAcrossTwelveExistingPages() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_LOCAL_MODEL"] == "1" else { throw XCTSkip("Requires the installed on-device model.") }
        let vault = temporaryVault()
        let names = ["Amber", "Birch", "Cedar", "Dune", "Elm", "Fern", "Grove", "Hazel", "Iris", "Juniper", "Kelp", "Larch"].map { $0 + " plot" }
        let pages = names.map { WikiPage(title: $0, body: WikiPage.metadata(.entity) + "# " + $0 + "\n\nHandwritten field marker.") }
        try vault.commit(pages, basedOn: vault.load(), operation: "create", detail: "Registered plots")
        let file = vault.root.appending(path: "Plant census.txt")
        let text = names.enumerated().map { "\($0.element) contained \($0.offset + 11) seedlings in the spring census." }.joined(separator: "\n")
        try text.write(to: file, atomically: true, encoding: .utf8)
        let library = WikiLibrary(root: vault.root)
        library.reload()
        await library.importFile(file)
        await library.discuss()
        await library.ingest()
        XCTAssertEqual(library.error, "")
        let state = try vault.load()
        let source = try XCTUnwrap(state.page("Source - Plant census.txt"))
        XCTAssertTrue(Set(names).isSubset(of: Set(source.links)), source.body)
        for name in names {
            let page = try XCTUnwrap(state.page(name))
            XCTAssertTrue(page.links.contains(source.title), name)
            XCTAssertTrue(page.body.contains("Handwritten field marker."), name)
        }
    }

    func testLiveOfflineWorkflow() async throws {
        guard ProcessInfo.processInfo.environment["GREAT_GUI_TEST_LOCAL_MODEL"] == "1" else {
            throw XCTSkip("Set GREAT_GUI_TEST_LOCAL_MODEL=1 to exercise the installed on-device model.")
        }
        if let reason = WikiAssistant.unavailableReason { XCTFail(reason); return }
        let vault = temporaryVault()
        let library = WikiLibrary(root: vault.root)
        library.reload()
        library.editSchema()
        library.schemaDraft = try XCTUnwrap(library.schemaDraft) + "\nPreserve plot numbers and observation dates."
        library.saveSchema()
        library.startNew("Basil", body: "# Basil\n\n## My field notes\nI marked plot A with a blue stake.")
        library.save()
        let first = "April 3 field record. In plot A, basil sprouted seven days after planting. The observer recorded seven days in the log."
        let second = "April 9 correction to the April 3 field record for the same basil in plot A: the recorded seven days was a transcription error. The dated photographs establish that basil sprouted twelve days after planting. Twelve days replaces the earlier seven-day claim."
        let source = vault.root.appending(path: "Field record.txt")
        try first.write(to: source, atomically: true, encoding: .utf8)
        await library.importFile(source)
        await library.discuss()
        XCTAssertEqual(library.error, "")
        XCTAssertFalse(library.takeaways.isEmpty)
        XCTAssertNil(try vault.load().page("Source - Field record.txt"))
        library.guidance = "Focus on plot A and the reported germination time."
        await library.ingest()
        XCTAssertNil(try vault.load().page("Source - Field record.txt"))
        await library.discuss()
        XCTAssertEqual(library.error, "")
        await library.ingest()
        XCTAssertEqual(library.error, "")
        let summary = try XCTUnwrap(library.state?.page("Source - Field record.txt"))
        XCTAssertTrue(summary.links.contains("Basil"), summary.body)
        XCTAssertTrue(library.state?.page("Basil")?.links.contains(summary.title) == true)

        let correction = vault.root.appending(path: "Correction.txt")
        try second.write(to: correction, atomically: true, encoding: .utf8)
        await library.importFile(correction)
        XCTAssertTrue(library.takeaways.isEmpty)
        await library.discuss()
        await library.ingest()
        XCTAssertEqual(library.error, "")
        let updated = try XCTUnwrap(library.state?.page("Basil"))
        let corrected = try XCTUnwrap(library.state?.page("Source - Correction.txt"))
        XCTAssertTrue(updated.body.contains("blue stake"))
        XCTAssertTrue(updated.links.contains(summary.title))
        XCTAssertTrue(updated.links.contains(corrected.title))
        let synthesis = try XCTUnwrap(updated.body.components(separatedBy: "<!-- synthesis -->").dropFirst().first?
            .components(separatedBy: "<!-- end synthesis -->").first)
        XCTAssertTrue(synthesis.localizedCaseInsensitiveContains("twelve") || synthesis.contains("12"), synthesis)
        XCTAssertTrue(synthesis.localizedCaseInsensitiveContains("seven") || synthesis.contains("7"), synthesis)
        let overview = try XCTUnwrap(library.state?.page("Overview"))
        XCTAssertTrue(overview.links.contains(summary.title))
        XCTAssertTrue(overview.links.contains(corrected.title))
        XCTAssertEqual(library.state?.page(summary.title), summary)
        library.question = "How many days did the corrected basil germination record for plot A establish, and which earlier value did it replace?"
        library.answerFormat = .comparison
        await library.ask()
        XCTAssertEqual(library.error, "")
        XCTAssertTrue(library.answer.hasPrefix("| Finding |"), library.answer)
        XCTAssertTrue(library.answer.localizedCaseInsensitiveContains("twelve") || library.answer.contains("12"), library.answer)
        XCTAssertTrue(library.answer.localizedCaseInsensitiveContains("seven") || library.answer.contains("7"), library.answer)
        let refs = WikiLinks.targets(in: library.answer)
        XCTAssertFalse(refs.isEmpty)
        XCTAssertTrue(refs.allSatisfy { library.state?.page($0) != nil })
        library.fileAnswer()
        library.title = "Plot A comparison"
        library.save()
        XCTAssertEqual(library.selectedPage?.kind, .comparison)
        library.search = "blue stake"
        XCTAssertTrue(library.matches.contains { $0.title == "Basil" })
        await library.review()
        XCTAssertEqual(library.error, "")
        XCTAssertTrue(library.report.contains("## Content review"), library.report)
        let conflicts = library.report.components(separatedBy: "## Content review").last?.components(separatedBy: "## Missing concepts").first ?? ""
        XCTAssertTrue(conflicts.localizedCaseInsensitiveContains("seven") || conflicts.contains("7"), conflicts)
        XCTAssertTrue(conflicts.localizedCaseInsensitiveContains("twelve") || conflicts.contains("12"), conflicts)
        XCTAssertFalse(WikiLinks.targets(in: conflicts).isEmpty)
        let reopened = WikiLibrary(root: vault.root)
        reopened.reload()
        let saved = try XCTUnwrap(reopened.state)
        XCTAssertEqual(saved.page("Plot A comparison")?.kind, .comparison)
        XCTAssertTrue(saved.backlinks(to: corrected.title).contains { $0.title == "Basil" })
        XCTAssertTrue(saved.schema.contains("Preserve plot numbers"))
        XCTAssertTrue(saved.index.contains("## Sources"))
        XCTAssertTrue(saved.index.contains("## Comparisons"))
        XCTAssertEqual(saved.log.components(separatedBy: "] ingest | ").count - 1, 2)
        XCTAssertTrue(saved.log.contains("query | "))
        XCTAssertTrue(saved.log.contains("lint | "))
        XCTAssertEqual(try WikiSource.text(at: vault.sourceURL("Field record.txt")), first)
        XCTAssertEqual(try WikiSource.text(at: vault.sourceURL("Correction.txt")), second)
        reopened.revisionMessage = "Verified correction"
        await reopened.readRevisions(save: true)
        XCTAssertEqual(reopened.error, "")
        XCTAssertTrue(reopened.revisions.contains("Verified correction"))
    }
}
