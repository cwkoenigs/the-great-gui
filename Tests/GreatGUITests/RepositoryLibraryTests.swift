import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import GreatGUI

@MainActor
final class RepositoryLibraryTests: XCTestCase {
    func testVercelOfferDetectsDeploymentEvidenceAndKeepsTheBoundPage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let infra = folder.appending(path: "docs/infra")
        try FileManager.default.createDirectory(at: infra, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func inspect() -> VercelInfrastructure {
            VercelInfrastructure(folder: folder, repository: "reports", gitProject: "team/reports")
        }
        XCTAssertFalse(inspect().detected)
        try "See https://reports.vercel.app/".write(to: folder.appending(path: "README.md"), atomically: true, encoding: .utf8)
        XCTAssertTrue(inspect().detected)
        XCTAssertEqual(inspect().host, "reports.vercel.app")
        try "<!-- vercel-deployment: reports.example.org -->\n".write(to: infra.appending(path: "development.MD"),
                                                                      atomically: true, encoding: .utf8)
        let draft = inspect()
        XCTAssertEqual(draft.host, "reports.example.org")
        XCTAssertEqual(draft.page, "docs/infra/development.MD")
        XCTAssertTrue(try draft.arguments().contains("team/reports"))
        draft.environment = "../outside"
        XCTAssertThrowsError(try draft.arguments())
    }

    func testInfraDetailsOnlyOffersEnvironmentDocumentsInTheSelectedRepo() throws {
        let library = RepositoryLibrary(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        func page(_ title: String, _ kind: String = "Docs") -> RepositoryLibrary.Page {
            .init(file: "/project/" + title, root: "/project", title: title, kind: kind)
        }
        let dev = page("docs/infra/development.md")
        let prod = page("docs/infra/production.MD")
        library.detail = .init(edges: [], pages: [prod, page("docs/infra/README.md"), page("docs/infra/notes/plan.md"),
            page("docs/infra/old.md", "Draft"), page("docs/infra/.temp.md"), page("docs/PLAN.md"), dev],
            unresolved: [], unavailable: [], warning: nil, captureWarning: nil)
        XCTAssertEqual(library.infrastructurePages.compactMap(\.infrastructureEnvironment), ["development", "production"])
        library.section = .connections
        library.openInfrastructure(prod)
        XCTAssertEqual(library.readingPage?.file, prod.file)
        library.detail = nil
        XCTAssertTrue(library.infrastructurePages.isEmpty)
    }

    func testReadMarkdownAndRejectEscapedPage() async throws {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let docs = base.appendingPathComponent("docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let file = docs.appendingPathComponent("README.md")
        try "# Field notes\n\nSee **operations**.".write(to: file, atomically: true, encoding: .utf8)
        let reader = RepositoryDocument()
        await reader.load(.init(file: file.path, root: docs.path, title: "README.md", kind: "Docs"))
        XCTAssertTrue(String(reader.body.characters).contains("See operations."))
        let outside = base.appendingPathComponent("other.md")
        try "Outside contents".write(to: outside, atomically: true, encoding: .utf8)
        let link = docs.appendingPathComponent("linked.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        await reader.load(.init(file: link.path, root: docs.path, title: "linked.md", kind: "Docs"))
        XCTAssertTrue(String(reader.body.characters).contains("Could not read"))
    }

    func testRegistrationReplay() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let root = env["GREAT_GUI_REPOSITORY_REPLAY"] else {
            throw XCTSkip("Run scripts/repository-demo.command for the registration replay.")
        }
        let replay = URL(fileURLWithPath: root).resolvingSymlinksInPath()
        guard replay.deletingLastPathComponent().path == FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path,
              replay.lastPathComponent.hasPrefix("great-gui-repositories."), env["DS_CANON"] == root + "/canon" else {
            XCTFail("Use the disposable repository fixture.")
            return
        }
        let suite = "great-gui.repository-replay." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let model = try Snapshot.model(registry: "", preferences: prefs)
        let library = model.repositories
        let old = replay.appending(path: "canon")
        let checkout = replay.appending(path: "tools")
        prefs.set(["tools": checkout.path], forKey: "repositoryFolders:" + old.path)
        prefs.set("tools", forKey: "lastRepository:" + old.path)
        let oldWatch = old.appending(path: "repos/tools.toml").path
        library.curationWatch.set(oldWatch, folder: checkout.path)
        await library.refresh()
        XCTAssertFalse(library.curationWatch.isWatching(oldWatch))
        XCTAssertTrue(library.curationWatch.isWatching(library.watchID("tools")))
        let migratedFolder = prefs.dictionary(forKey: "repositoryFolders:" + (library.catalog?.workspace ?? ""))?["tools"] as? String
        XCTAssertEqual(migratedFolder, checkout.path)
        XCTAssertEqual(library.selected, "tools")
        XCTAssertEqual(library.catalog?.entries.map(\.name), ["tools"], library.error ?? "")
        let fixtureFolder = replay.appendingPathComponent("projects/reports")
        let record = model.wiki.vault.root.appending(path: "Projects/repos/reports.toml")
        library.beginRegistration()
        library.source = env["GREAT_GUI_REPLAY_SOURCE"] ?? fixtureFolder.path
        await library.inspectSource()
        XCTAssertFalse(library.enteringSource, library.sheetError ?? "")
        XCTAssertEqual(library.project, "example/reports")
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
        await library.register()
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.appending(path: "repos/reports.toml").path))
        let registered = try XCTUnwrap(library.entry?.folder, library.sheetError ?? library.error ?? "")
        let folder = URL(fileURLWithPath: registered)
        if env["GREAT_GUI_REPLAY_SOURCE"] != nil {
            let projects = replay.appending(path: "internal-apps/Projects").resolvingSymlinksInPath()
            XCTAssertEqual(folder.deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath().path,
                           projects.path)
        }
        let showVercel = env["GREAT_GUI_REPLAY_VERCEL_SETUP"] == "1"
        if showVercel {
            XCTAssertTrue(library.vercelDetected)
            let offer = try XCTUnwrap(library.vercelOffer)
            XCTAssertEqual(offer.host, "reports.vercel.app")
            await offer.suggestProductionHost()
            XCTAssertEqual(offer.host, "reports.example.org")
            XCTAssertTrue(model.scheduled.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "docs/infra/production.md").path))
        } else {
            XCTAssertNil(library.vercelOffer)
        }
        XCTAssertTrue(FileManager.default.contentsEqual(atPath: registered + "/README.md", andPath: fixtureFolder.appendingPathComponent("README.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
        XCTAssertEqual(library.pages.map(\.title), ["README.md", "docs/operations.md"])
        library.query = "operaTIONS"
        XCTAssertEqual(library.visiblePages.map(\.title), ["docs/operations.md"])
        let reader = RepositoryDocument()
        await reader.load(try XCTUnwrap(library.page))
        XCTAssertTrue(String(reader.body.characters).contains("reviewed monthly report"))
        await model.wiki.mountProject("reports")
        XCTAssertEqual(model.wiki.selection, "Project / reports", model.wiki.error)
        model.wiki.search = "Archive worksheet"
        XCTAssertEqual(model.wiki.matches.map(\.title), ["Project / reports / Docs / docs/operations.md"])
        library.section = .captures
        XCTAssertEqual(Set(library.pages.map(\.kind)), ["Draft", "Flushed", "Published"])
        XCTAssertFalse(library.pages.contains { $0.title == "Unrelated record" })
        library.section = .connections
        let edge = try XCTUnwrap(library.detail?.edges.first, library.error ?? "Missing connection")
        XCTAssertEqual(edge.to, "tools")
        XCTAssertTrue(edge.declared && edge.mentioned && !edge.indexed)
        XCTAssertTrue(edge.where.contains("README.md:3"))
        await library.select(edge.to)
        XCTAssertEqual(library.detail?.edges.first?.from, "reports")
        let reopened = RepositoryLibrary(preferences: prefs, workspace: .init(wikiRoot: model.wiki.vault.root))
        await reopened.refresh()
        XCTAssertEqual(reopened.selected, "tools")
        XCTAssertEqual(reopened.catalog?.entries.first { $0.name == "reports" }?.folder, library.catalog?.entries.first { $0.name == "reports" }?.folder)
        await library.select("reports")
        try await exerciseCuration(library)
        library.section = .connections
        if env["GREAT_GUI_REPLAY_CURATION"] == "1" {
            let watch = library.curationWatch
            let id = library.watchID("reports")
            watch.set(id, folder: registered)
            await watch.scan()
            XCTAssertEqual(watch.status[id]?.drafts, 1)
            let changed = UpdateCheck.git(["-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false",
                                           "-c", "user.name=Demo", "-c", "user.email=demo@example.invalid",
                                           "commit", "--allow-empty", "-qm", "Review the report workflow"], in: folder, timeout: 5)
            XCTAssertEqual(changed.status, 0)
            await watch.scan()
            XCTAssertNotNil(watch.changedHead(id))
            library.section = .captures
            let newDraft = folder.appending(path: ".ds/captures/lesson.md")
            try "# Review lesson".write(to: newDraft, atomically: true, encoding: .utf8)
            await watch.scan()
            await library.refreshWatchedDrafts()
            XCTAssertTrue(library.listedDraftFiles.contains("lesson.md"))
            try FileManager.default.removeItem(at: newDraft)
            await watch.scan()
            await library.refreshWatchedDrafts()
            XCTAssertFalse(library.listedDraftFiles.contains("lesson.md"))
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Snapshot.size),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Repository library · Disposable project wiki"
        window.appearance = NSAppearance(named: .darkAqua)
        let showDocs = env["GREAT_GUI_REPOSITORY_SHOW_DOCS"] == "1"
        let showDocsHome = env["GREAT_GUI_REPLAY_DOCS_HOME"] == "1"
        let showNavigation = env["GREAT_GUI_REPLAY_NAVIGATION"] == "1"
        if showNavigation {
            window.setContentSize(NSSize(width: 830, height: 745))
        }
        let showRepositoryArticle = env["GREAT_GUI_REPLAY_REPO_READER"] == "1"
        let showInfrastructure = env["GREAT_GUI_REPLAY_INFRA"] == "1"
        if showInfrastructure && showDocs { model.docs.showingChat = false }
        if showInfrastructure {
            let file = folder.appending(path: "docs/infra/development.md")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try """
            # Development

            ## Build info

            <!-- vercel-deployment: reports.example.org -->

            | Field | Value |
            | --- | --- |
            | Branch | main |
            | Vercel target | production |
            | Commit | 9f21a8b19f21a8b19f21a8b19f21a8b19f21a8b1 |
            | App target | Development reporting service |

            <!-- /vercel-deployment -->

            ## Runtime identity

            | Field | Value |
            | --- | --- |
            | Role | Report reader |

            ## App configuration

            | Setting | Value |
            | --- | --- |
            | Report previews | Enabled |
            """
                .write(to: file, atomically: true, encoding: .utf8)
            if env["GREAT_GUI_REPLAY_RESUME"] == "1" {
                try """
                ---
                deployment_page: docs/infra/development.md
                deployment_label: Tablet site
                ---
                # Project handoff

                ## Last verified

                The monthly totals matched. [Verification](operations.md#publishing)

                ## Next step

                Check a month with missing entries.
                """.write(to: folder.appending(path: "docs/HANDOFF.md"), atomically: true, encoding: .utf8)
                let editor = HandoffReview()
                await editor.open("reports", in: library)
                XCTAssertNil(editor.error)
                editor.draft = editor.draft.replacingOccurrences(of: "Check a month with missing entries.",
                                                                  with: "Check a month with missing entries and reconcile the total.")
                await editor.save(in: library, docs: model.docs)
                XCTAssertNil(editor.error)
                XCTAssertNil(editor.repository)
            }
            await library.refresh()
        }
        if showRepositoryArticle { library.section = .docs }
        if showVercel {
            library.section = .docs
            library.offerVercel()
            await library.vercelOffer?.suggestProductionHost()
        }
        if showDocsHome {
            // Build an older site, then restore the registration outside the application.
            let saved = replay.appending(path: "reports.toml")
            try FileManager.default.moveItem(at: record, to: saved)
            model.docs.openReader()
            let deadline = Date().addingTimeInterval(150)
            while model.docs.url == nil {
                if let note = model.docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
                guard Date() < deadline else { throw DocsBuild.Failure(message: "Initial site did not open") }
                try await Task.sleep(for: .milliseconds(100))
            }
            let base = try XCTUnwrap(model.docs.url)
            let (data, _) = try await URLSession.shared.data(from: base)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("/repositories/repo-reports/overview/"))
            try FileManager.default.moveItem(at: saved, to: record)
        }
        if env["GREAT_GUI_REPLAY_TEST_HANDOFF"] == "1" {
            try FileManager.default.copyItem(at: replay.appending(path: "handoff.md"), to: folder.appending(path: "docs/HANDOFF.md"))
        }
        let handoffReview = HandoffReview()
        if showDocs {
            window.title = "Repository docs · Disposable project wiki"
            window.contentView = NSHostingView(rootView: DocsScreen(handoff: handoffReview).environment(model))
        } else {
            window.contentView = NSHostingView(rootView: RepositoryScreen().environment(model))
        }
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate()
        if showDocsHome {
            let deadline = Date().addingTimeInterval(150)
            while true {
                if let note = model.docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
                if let root = window.contentView, let web = webView(in: root),
                   (try? await web.evaluateJavaScript(
                    "document.querySelector('article a[href*=repo-reports]')?.textContent") as? String) == "reports" { break }
                guard Date() < deadline else { throw DocsBuild.Failure(message: "The Docs home page missed the new registration") }
                try await Task.sleep(for: .milliseconds(100))
            }
        } else if showDocs {
            try await verifyReader(in: window, docs: model.docs)
            if env["GREAT_GUI_REPLAY_TEST_HANDOFF"] == "1" {
                model.docs.showingChat = false
                try await verifyTestHandoff(in: window, model: model, review: handoffReview, folder: folder,
                                            receipt: replay.appending(path: "test-run.json"))
            } else if showNavigation || showInfrastructure {
                let checks = model.registryURL.deletingLastPathComponent().appending(path: "docs-cache/infra-checks")
                try await verifyOverviewNavigation(in: window, docs: model.docs, checks: showInfrastructure ? checks : nil)
            } else {
                try await verifyAskDocsFocus(in: window, docs: model.docs)
            }
            if env["GREAT_GUI_REPLAY_LIVE_MARKDOWN"] == "1" {
                try await verifyLiveMarkdown(in: window, docs: model.docs, folder: folder)
            }
        }
        if showRepositoryArticle {
            try await verifyRepositoryArticle(in: window, model: model, folder: folder)
        }
        if showInfrastructure && !showDocs {
            library.openInfrastructure(try XCTUnwrap(library.infrastructurePages.first))
            let deadline = Date().addingTimeInterval(120)
            while true {
                if let note = model.docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
                if let root = window.contentView, let web = webView(in: root),
                   web.url == model.docs.repositoryPageURL(in: "reports", file: "docs/infra/development.md"),
                   (try? await web.evaluateJavaScript("document.querySelector('article tbody td')?.textContent") as? String) == "Branch" { break }
                guard Date() < deadline else { throw DocsBuild.Failure(message: "Infra Details did not open the environment page.") }
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        let findBehavior = env["GREAT_GUI_REPLAY_BEHAVIOR"] == "1"
        if findBehavior || env["GREAT_GUI_REPLAY_CALLERS"] == "1" {
            let chat = model.docs.chat
            if let provider = env["GREAT_GUI_CALLERS_PROVIDER"] { chat.provider = try XCTUnwrap(DocsChat.Provider(rawValue: provider)) }
            chat.draft = findBehavior ? "Where does reports decide if enough people reviewed a report to publish it?"
                                      : "What calls build_report in reports?"
            let expectedLine = findBehavior ? 9 : 5
            chat.submit()
            let deadline = Date().addingTimeInterval(160)
            while chat.asking && Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
            let citation = try XCTUnwrap(chat.messages.last?.sources.first { $0.file == "reports.py" && $0.line == expectedLine },
                                         chat.note?.fix ?? "Expected the publishing code citation.")
            var destination = citation
            if findBehavior {
                for callLine in [13, 17] {
                    chat.draft = "What calls that?"
                    chat.submit()
                    let followUpDeadline = Date().addingTimeInterval(160)
                    while chat.asking && Date() < followUpDeadline { try await Task.sleep(for: .milliseconds(100)) }
                    destination = try XCTUnwrap(chat.messages.last?.sources.first { $0.file == "reports.py" && $0.line == callLine },
                                                chat.note?.fix ?? "Expected the call site on line " + String(callLine))
                }
            }
            var opened: [URL] = []
            let launcher = DocsLibrary(cache: replay.appending(path: "citation-test"), preferences: prefs,
                                       openURL: { opened.append($0); return true })
            await launcher.openCitation(destination, repositories: library)
            let editor = try XCTUnwrap(opened.first)
            XCTAssertEqual(editor.scheme, "vscode")
            XCTAssertEqual(editor.path(percentEncoded: false), folder.appending(path: "reports.py").path + ":" + String(findBehavior ? 17 : expectedLine))
        }
        if env["GREAT_GUI_REPLAY_RECENT"] == "1" {
            let source = DocsChat.Source(id: "operations", title: "reports · docs/operations.md",
                                         path: try XCTUnwrap(model.docs.currentSource), fragment: "publishing")
            try model.docs.recentQuestions.save(.init(question: "Where are the report publishing instructions?",
                                                      summary: "The Publishing section in the reports operations guide covers the reviewed monthly report.",
                                                      suggestion: "Which worksheets need review before publishing?",
                                                      documentation: .init(path: source.path, reason: "A short FAQ would give first-time publishers a direct link to the publishing checklist."),
                                                      documentationReviewed: true),
                                                sources: [source], provider: .codex)
            model.docs.section = .recent
        }
        if let path = env["GREAT_GUI_REPOSITORY_REPLAY_PNG"] {
            try await Task.sleep(for: .milliseconds(250))
            window.displayIfNeeded()
            let capture = env["GREAT_GUI_REPLAY_TEST_HANDOFF"] == "1" ? try XCTUnwrap(window.attachedSheet) : window
            let view = try XCTUnwrap(capture.contentView?.superview ?? capture.contentView)
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            if showInfrastructure && showDocs, let web = webView(in: view) {
                // AppKit's cached bitmap omits the separately composited WebKit content.
                let reader = try await web.takeSnapshot(configuration: nil)
                let frame = view.convert(web.bounds, from: web)
                let target = view.isFlipped
                    ? NSRect(x: frame.minX, y: view.bounds.maxY - frame.maxY, width: frame.width, height: frame.height)
                    : frame
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
                reader.draw(in: target)
                NSGraphicsContext.restoreGraphicsState()
            }
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: path), options: .atomic)
            if env["GREAT_GUI_REPOSITORY_SNAPSHOT_ONLY"] == "1" {
                if env["GREAT_GUI_REPLAY_TEST_HANDOFF"] == "1" {
                    let approved = handoffReview.draft
                    await handoffReview.save(in: library, docs: model.docs)
                    XCTAssertNil(handoffReview.error)
                    XCTAssertEqual(try String(contentsOf: folder.appending(path: "docs/HANDOFF.md"), encoding: .utf8), approved)
                    let web = try XCTUnwrap(webView(in: try XCTUnwrap(window.contentView)))
                    let deadline = Date().addingTimeInterval(90)
                    let updated = """
                        document.querySelector('article')?.innerText.includes('monthly report reconciled across both fixtures')
                        && !Array.from(document.querySelectorAll('article button')).some(b => b.textContent === 'Review test handoff')
                        """
                    while (try? await web.evaluateJavaScript(updated) as? Bool) != true {
                        guard Date() < deadline else { throw DocsBuild.Failure(message: "The approved handoff did not appear.") }
                        try await Task.sleep(for: .milliseconds(120))
                    }
                }
                if showVercel {
                    let offer = try XCTUnwrap(library.vercelOffer)
                    await library.acceptVercel(using: model)
                    XCTAssertNil(library.vercelOffer, offer.problem ?? "")
                    let record = try String(contentsOf: folder.appending(path: offer.page), encoding: .utf8)
                    // The page is bound to the hostname. The live commit stays in the cache, out of the checkout.
                    XCTAssertTrue(record.contains("<!-- vercel-deployment: " + offer.host.lowercased() + " -->\n<!-- /vercel-deployment -->"))
                    XCTAssertFalse(record.contains("1234567890123456789012345678901234567890"))
                    XCTAssertEqual(model.scheduled.map(\.name), [offer.commandName])
                    XCTAssertTrue(model.scheduler.isLoaded(offer.commandName))
                    XCTAssertEqual(library.infrastructurePages.map(\.title), [offer.page])
                    library.offerVercel()
                    XCTAssertEqual(model.existingInfraSchedule(for: try XCTUnwrap(library.vercelOffer)), offer.commandName)
                    try await model.configureVercel(offer)
                    XCTAssertEqual(model.scheduled.count, 1)
                }
                if env["GREAT_GUI_REPLAY_RECENT"] == "1" {
                    let entry = try XCTUnwrap(model.docs.recentQuestions.entries.first)
                    let draft = try await library.faq(entry)
                    let file = URL(fileURLWithPath: draft.folder).appending(path: draft.file)
                    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
                    let result = try await library.faq(entry, approved: draft)
                    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), draft.markdown)
                    try model.docs.recentQuestions.finishDocumentation(entry.id, file: file.path)
                    XCTAssertEqual(result.file, draft.file)
                    XCTAssertEqual(model.docs.recentQuestions.entries.first?.savedFile, file.path)
                }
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
    private func verifyAskDocsFocus(in window: NSWindow, docs: DocsLibrary) async throws {
        func typeInQuestion(_ text: String) async throws {
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline {
                if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                    editor.insertText(text, replacementRange: editor.selectedRange())
                    return
                }
                try await Task.sleep(for: .milliseconds(30))
            }
            throw DocsBuild.Failure(message: "Ask Docs did not focus the question field")
        }
        docs.showingChat = false
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        docs.askDocs()
        try await typeInQuestion("Where")
        XCTAssertEqual(docs.chat.draft, "Where")
        docs.section = .recent
        XCTAssertTrue(window.makeFirstResponder(nil))
        docs.askDocs()
        try await typeInQuestion(" is the publishing guide?")
        XCTAssertEqual(docs.chat.draft, "Where is the publishing guide?")
        XCTAssertTrue(docs.chat.messages.isEmpty)
        docs.chat.draft = ""
        docs.section = .reader
    }

    private func webView(in view: NSView) -> WKWebView? {
        if let web = view as? WKWebView { return web }
        return view.subviews.compactMap { webView(in: $0) }.first
    }

    private func verifyRepositoryArticle(in window: NSWindow, model: AppModel, folder: URL) async throws {
        let docs = model.docs
        let library = model.repositories
        docs.openReader()
        let deadline = Date().addingTimeInterval(180)
        while docs.url == nil {
            if let note = docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
            guard Date() < deadline else { throw DocsBuild.Failure(message: "Docs build timed out") }
            try await Task.sleep(for: .milliseconds(100))
        }
        let name = "docs/handbook/operations/checks/README.md"
        let file = folder.appending(path: name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        # Publishing checks

        ## Review

        | Check | Owner |
        | --- | --- |
        | Totals | Reviewer |

        [Project overview](../../../../README.md)
        """.write(to: file, atomically: true, encoding: .utf8)
        library.query = "operations/checks"
        while library.visiblePages.map(\.title) != [name] || docs.repositoryPageURL(in: "reports", file: name) == nil {
            if let note = docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
            guard Date() < deadline else { throw DocsBuild.Failure(message: "New file did not appear in repository Docs after saving") }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(library.visiblePages.map(\.title), [name])
        library.selectPage(try XCTUnwrap(library.visiblePages.first))
        var reopened = false
        while Date() < deadline {
            if let note = docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
            if let root = window.contentView, let web = webView(in: root),
               let article = docs.repositoryPageURL(in: "reports", file: name), web.url == article,
               (try? await web.evaluateJavaScript("document.querySelector('article table tbody td')?.textContent") as? String) == "Totals" {
                let link = try await web.evaluateJavaScript("document.querySelector('article a[href*=page-readme-]')?.href") as? String
                XCTAssertEqual(link, docs.repositoryPageURL(in: "reports", file: "README.md")?.absoluteString)
                XCTAssertNil(docs.currentSource)
                if reopened { return }
                _ = try await web.evaluateJavaScript("document.querySelector('article a[href*=page-readme-]').click(); true")
                let readme = try XCTUnwrap(docs.repositoryPageURL(in: "reports", file: "README.md"))
                while web.url != readme && Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
                XCTAssertEqual(web.url, readme)
                library.readingFile = nil
                XCTAssertNil(library.readingPage)
                XCTAssertEqual(library.query, "operations/checks")
                while webView(in: root) != nil && Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
                library.selectPage(try XCTUnwrap(library.visiblePages.first))
                reopened = true
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Expected the deeply nested Markdown table in the repository’s embedded reader.")
    }

    private func verifyTestHandoff(in window: NSWindow, model: AppModel, review: HandoffReview,
                                   folder: URL, receipt: URL) async throws {
        let web = try XCTUnwrap(webView(in: try XCTUnwrap(window.contentView)))
        let page = folder.appending(path: "docs/HANDOFF.md")
        let original = try String(contentsOf: page, encoding: .utf8)
        model.docs.openSource("repositories/repo-reports/overview/", fragment: "resume-project")
        func waitFor(_ description: String, _ ready: () async throws -> Bool) async throws {
            let deadline = Date().addingTimeInterval(100)
            while Date() < deadline {
                if (try? await ready()) == true { return }
                try await Task.sleep(for: .milliseconds(150))
            }
            throw DocsBuild.Failure(message: "Timed out waiting for " + description)
        }
        try await waitFor("the original handoff") {
            try await web.evaluateJavaScript("document.querySelector('article')?.innerText.includes('Reviewed last month.')") as? Bool == true
        }
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        run.arguments = ["ds-next", "learn-handoff"]
        run.currentDirectoryURL = folder
        let input = try FileHandle(forReadingFrom: receipt)
        defer { try? input.close() }
        run.standardInput = input
        try run.run()
        try await waitFor("the test reporter") { !run.isRunning }
        XCTAssertEqual(run.terminationStatus, 0)
        let button = "Array.from(document.querySelectorAll('article button')).find(b => b.textContent === 'Review test handoff')"
        try await waitFor("a draft on the open overview") { try await web.evaluateJavaScript("!!" + button) as? Bool == true }
        _ = try await web.evaluateJavaScript(button + ".click()")
        try await waitFor("the populated review sheet") { window.attachedSheet != nil && review.original?.runID != nil }
        XCTAssertEqual(review.original?.draftSource, "Codex and test results")
        XCTAssertTrue(review.draft.contains("monthly report reconciled across both fixtures"))
        XCTAssertTrue(review.draft.contains("Check another month."))
        XCTAssertEqual(try String(contentsOf: page, encoding: .utf8), original)

    }

    private func verifyOverviewNavigation(in window: NSWindow, docs: DocsLibrary, checks: URL?) async throws {
        let root = try XCTUnwrap(window.contentView)
        let web = try XCTUnwrap(webView(in: root))
        func waitFor(_ condition: String, timeout: TimeInterval = 10) async throws {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if (try? await web.evaluateJavaScript(condition) as? Bool) == true { return }
                try await Task.sleep(for: .milliseconds(80))
            }
            let state = try? await web.evaluateJavaScript(
                "[location.pathname, document.visibilityState, document.querySelector('.repo-production-status')?.textContent].join(' · ')")
            throw DocsBuild.Failure(message: "Reader did not satisfy " + condition + " · " + (state as? String ?? ""))
        }
        func click(_ selector: String) async throws {
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                let coords = try await web.callAsyncJavaScript("""
                    const el = document.querySelector(selector);
                    if (!el) return null;
                    el.scrollIntoView({block:'center', behavior:'instant'});
                    const r = el.getBoundingClientRect();
                    const x = r.x + r.width / 2, y = r.y + r.height / 2;
                    return el.contains(document.elementFromPoint(x,y)) ? [x,y] : null;
                    """, arguments: ["selector": selector], in: nil, contentWorld: .page)
                if let xy = coords as? [Double] {
                    let point = web.convert(NSPoint(x: xy[0], y: web.isFlipped ? xy[1] : web.bounds.height - xy[1]), to: nil)
                    let containerPoint = root.superview?.convert(point, from: nil) ?? point
                    let target = try XCTUnwrap(root.hitTest(containerPoint))
                    XCTAssertTrue(target.isDescendant(of: web), "Reader control is covered: " + selector)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        let mouse = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                            eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
                        if type == .leftMouseDown { target.mouseDown(with: mouse) }
                        else { target.mouseUp(with: mouse) }
                    }
                    return
                }
                try await Task.sleep(for: .milliseconds(80))
            }
            throw DocsBuild.Failure(message: "Missing visible reader control " + selector)
        }
        docs.openSource("repositories/repo-reports/overview/")
        if let checks {
            let selector = "article a.button[title='Open infrastructure details']"
            try await waitFor("location.pathname.endsWith('/overview/') && !!window.docusaurusRoot")
            let destination = try XCTUnwrap(docs.repositoryPageURL(in: "reports", file: "docs/infra/development.md"))
            let label = try await web.evaluateJavaScript("document.querySelector(\"\(selector)\")?.textContent")
            XCTAssertEqual(label as? String, "Infra Details")
            try await waitFor("document.querySelector('.repo-production-status')?.innerText.includes('No successful check recorded')")
            try await waitFor("document.querySelector('.repo-production-status code')?.textContent === '9f21a8b1'")
            try await click(selector)
            try await waitFor("document.querySelector('article')?.innerText.includes('Development reporting service')")
            XCTAssertEqual(web.url, destination)
            docs.openSource("repositories/repo-reports/overview/")
            try await waitFor("document.querySelector('.repo-production-status')?.innerText.includes('No successful check recorded')")
            let key = try await web.evaluateJavaScript("document.querySelector(\"\(selector)\").dataset.infraKey")
            let receiptKey = try XCTUnwrap(key as? String)
            _ = try XCTUnwrap(receiptKey.wholeMatch(of: #/[0-9a-f]{64}/#))
            try FileManager.default.createDirectory(at: checks, withIntermediateDirectories: true)
            let sha = String(repeating: "4a78edc1", count: 5)
            let prior = String(repeating: "9f21a8b1", count: 5)
            let comparison = "https://github.com/example/reports/compare/\(prior)..\(sha)"
            let checked = "2026-11-27T14:32:15+00:00"
            var receipt: [String: Any] = ["commit": sha, "checkedAt": checked, "previousCommit": prior,
                                          "changeUrl": comparison, "changeView": "compare"]
            try JSONSerialization.data(withJSONObject: receipt)
                .write(to: checks.appending(path: receiptKey + ".json"), options: .atomic)
            _ = try await web.evaluateJavaScript("window.dispatchEvent(new Event('pageshow'))")
            try await waitFor("document.querySelector('.repo-production-status time')?.dateTime === '\(checked)'")
            try await waitFor("document.querySelector('.repo-production-status code')?.title === '\(sha)'")
            try await waitFor("!document.querySelector('.repo-deploy-summary')")
            let link = ".repo-production-status a"
            try await waitFor("document.querySelector('\(link)')?.href === '\(comparison)'")
            // Capture the real mouse click in the fixture without opening a browser on a demo repository.
            _ = try await web.evaluateJavaScript("""
                document.querySelector('\(link)').addEventListener('click', event => {
                  event.preventDefault(); document.body.dataset.openedCommit = event.currentTarget.href;
                }, {once:true})
                """)
            try await click(link)
            try await waitFor("document.body.dataset.openedCommit === '\(comparison)'")
            let nextCheck = "2026-11-27T14:37:15+00:00"
            receipt["checkedAt"] = nextCheck
            receipt["summary"] = ["basis": "range", "detail": "2 commits · 3 files changed",
                                  "highlights": ["Include monthly totals in exports", "Keep archived reports out of the monthly count"]]
            try JSONSerialization.data(withJSONObject: receipt)
                .write(to: checks.appending(path: receiptKey + ".json"), options: .atomic)
            try await waitFor("document.querySelector('.repo-production-status time')?.dateTime === '\(nextCheck)'", timeout: 45)
            try await waitFor("document.querySelector('.repo-deploy-summary')?.innerText.includes('2 commits · 3 files changed')")
            try await waitFor("document.querySelector('.repo-deploy-summary')?.innerText.includes('Include monthly totals in exports')")
            if ProcessInfo.processInfo.environment["GREAT_GUI_REPLAY_RESUME"] == "1" {
                try await waitFor("document.querySelector('article').innerText.includes('Check a month with missing entries and reconcile the total.')")
                try await waitFor("document.querySelector('article').innerText.includes('Tablet site')")
                try await click("article a[href$='#publishing']")
                try await waitFor("location.pathname.includes('/page-operations-') && location.hash === '#publishing'")
                docs.openSource("repositories/repo-reports/overview/", fragment: "resume-project")
                try await waitFor("location.hash === '#resume-project' && document.querySelector('.repo-production-status time')?.dateTime === '\(nextCheck)'")
                try await waitFor("document.querySelector('article').innerText.includes('The monthly totals matched.')")
            }
            return
        }
        try await waitFor("location.pathname.endsWith('/overview/') && innerWidth < 997 && !!window.docusaurusRoot")
        try await click(".navbar__toggle")
        try await waitFor("document.querySelector('.navbar__toggle')?.getAttribute('aria-expanded') === 'true'")
        try await click(".navbar-sidebar__close")
        try await waitFor("document.querySelector('.navbar__toggle')?.getAttribute('aria-expanded') === 'false'")
        try await click(".theme-doc-toc-mobile summary")
        try await waitFor("!!document.querySelector('.theme-doc-toc-mobile a[href=\"#captures\"]')?.offsetHeight")
        try await click(".theme-doc-toc-mobile a[href='#captures']")
        try await waitFor("location.hash === '#captures'")
        try await click(".breadcrumbs a[href='/repositories/']")
        try await waitFor("location.pathname === '/repositories/' && !!document.querySelector('article a[href*=repo-reports]')")
        try await click("article a[href*='repo-reports/overview']")
        try await waitFor("location.pathname.endsWith('/overview/') && document.querySelectorAll('.breadcrumbs__item').length === 3")
        try await click("article a[href*='/docs/page-operations-']")
        try await waitFor("!!document.querySelector('.breadcrumbs a[href*=\"/docs/\"]')")
        try await click(".breadcrumbs a[href$='/docs/']")
        try await waitFor("location.pathname.endsWith('/repo-reports/docs/') && !!document.querySelector('article a[href*=page-operations-]')")
        try await click(".breadcrumbs a[href$='/overview/']")
        try await waitFor("location.pathname.endsWith('/overview/')")
        try await click(".theme-doc-toc-mobile summary")
        try await waitFor("!!document.querySelector('.theme-doc-toc-mobile a')?.offsetHeight")
    }

    private func verifyReader(in window: NSWindow, docs: DocsLibrary) async throws {
        docs.openReader()
        let deadline = Date().addingTimeInterval(150)
        while docs.url == nil {
            if let note = docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
            guard Date() < deadline else { throw DocsBuild.Failure(message: "Docs build timed out") }
            try await Task.sleep(for: .milliseconds(100))
        }
        let base = try XCTUnwrap(docs.url)
        let (homeData, _) = try await URLSession.shared.data(from: base)
        XCTAssertTrue(String(decoding: homeData, as: UTF8.self).contains("repositories/repo-reports/overview"))
        let overview = base.appending(path: "repositories/repo-reports/overview/")
        let (data, _) = try await URLSession.shared.data(from: overview)
        let html = String(decoding: data, as: UTF8.self)
        let match = try XCTUnwrap(html.range(of: #"repositories/repo-reports/docs/page-operations-[a-z0-9]+/"#, options: .regularExpression))
        let path = String(html[match])
        XCTAssertTrue(html.contains("repositories/repo-reports/captures/page-draft-"))
        docs.openSource(path, fragment: "publishing")
        while Date() < deadline {
            if let root = window.contentView, let web = webView(in: root),
               docs.currentSource == path,
               let text = try? await web.evaluateJavaScript("document.querySelector('article')?.innerText") as? String,
               text.contains("Publish the reviewed monthly report."),
               (try? await web.evaluateJavaScript("""
                   (() => {
                       const target = document.querySelector(':target');
                       if (target?.id !== 'publishing') return false;
                       const top = target.getBoundingClientRect().top;
                       return top >= 0 && top < innerHeight && scrollY > 0;
                   })()
                   """) as? Bool) == true {
                XCTAssertEqual(docs.currentRepository, "reports")
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Expected the repository operations article in the embedded Docs reader.")
    }

    private func verifyLiveMarkdown(in window: NSWindow, docs: DocsLibrary, folder: URL) async throws {
        let root = try XCTUnwrap(window.contentView)
        let web = try XCTUnwrap(webView(in: root))
        func waitForPage(_ expression: String) async throws {
            let deadline = Date().addingTimeInterval(120)
            while Date() < deadline {
                if let note = docs.note, !note.ok { throw DocsBuild.Failure(message: note.fix) }
                if (try? await web.evaluateJavaScript(expression) as? Bool) == true { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw DocsBuild.Failure(message: "The open reader did not display the saved Markdown")
        }
        let operations = folder.appending(path: "docs/operations.md")
        let original = try String(contentsOf: operations, encoding: .utf8)
        try original.replacingOccurrences(of: "Publish the reviewed monthly report.", with: "Publish the signed monthly report.")
            .write(to: operations, atomically: true, encoding: .utf8)
        try await waitForPage("document.querySelector('article')?.textContent.includes('Publish the signed monthly report.')")
        XCTAssertEqual(web.url?.fragment, "publishing")

        let nested = folder.appending(path: "docs/guides/review.md")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Review checklist\n\nConfirm the report totals.".write(to: nested, atomically: true, encoding: .utf8)
        try await waitForPage("!!document.querySelector('.menu a[href*=page-review-]')")
        _ = try await web.evaluateJavaScript("document.querySelector('.menu a[href*=page-review-]').click(); true")
        try await waitForPage("document.querySelector('article')?.textContent.includes('Confirm the report totals.')")
        XCTAssertEqual(web.url, docs.repositoryPageURL(in: "reports", file: "docs/guides/review.md"))
    }

    private func exerciseCuration(_ library: RepositoryLibrary) async throws {
        func wait(_ description: String, until ready: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(15)
            while !ready() {
                guard Date() < deadline else { throw DocsBuild.Failure(message: description) }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        for (action, prompt) in [(RepositoryLibrary.Action.capture, "Title:"),
                                 (.decision, "Title:"), (.flush, "File these drafts in the local wiki?")] {
            library.startCuration(action)
            let session = try XCTUnwrap(library.session)
            defer { if library.session === session { session.terminal.terminate() } }
            func screen() -> String { String(decoding: session.terminal.getBufferAsData(), as: UTF8.self) }
            try await wait("Missing " + action.title + " prompt") { screen().contains(prompt) }
            await library.select("tools")
            XCTAssertEqual(library.selected, "reports")
            if action == .flush {
                XCTAssertTrue(screen().contains("Draft.md"))
                XCTAssertFalse(screen().contains("Flushed.md"))
            }
            if action == .decision {
                session.terminal.send(txt: "Review totals\r")
                try await wait("Missing details prompt") { screen().contains("Details:") }
                session.terminal.send(txt: "Use the reviewed totals.\r")
            } else if action == .flush {
                session.terminal.send(txt: "n\r")
            } else {
                library.closeCuration()
            }
            if action != .capture {
                try await wait("Session did not exit") { library.sessionResult != nil }
                library.closeCuration()
            }
            try await wait("Repository did not refresh") { library.session == nil && !library.busy }
            XCTAssertNil(library.error)
            XCTAssertEqual(library.section, action == .decision ? .docs : .captures)
            if action == .decision { XCTAssertEqual(library.page?.title, "DECISIONS.md") }
        }
    }

}
