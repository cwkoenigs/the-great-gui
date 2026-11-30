import Foundation
import XCTest
@testable import GreatGUI

@MainActor
final class DocsChatTests: XCTestCase {
    func testLiveRepoQuestionFromDocsHome() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let question = env["GREAT_GUI_TEST_DOCS_QUESTION"],
              let expectedPath = env["GREAT_GUI_TEST_DOCS_CITATION"] else {
            throw XCTSkip("Set a live Docs question and expected citation path to exercise the installed provider.")
        }
        let suite = "docs-live-questions-" + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let docs = DocsLibrary(preferences: preferences)
        XCTAssertNil(docs.currentSource)
        docs.chat.draft = question
        docs.chat.submit(currentSource: docs.currentSource)
        let deadline = Date().addingTimeInterval(160)
        while docs.chat.asking && Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(docs.chat.asking)
        XCTAssertNil(docs.chat.note)
        XCTAssertTrue(docs.chat.messages.last?.sources.contains { $0.path == expectedPath } == true)
        if env["GREAT_GUI_TEST_RECENT_QUESTION"] == "1" {
            let entry = try XCTUnwrap(docs.recentQuestions.entries.first, docs.chat.note?.fix ?? "")
            XCTAssertFalse(entry.summary.isEmpty)
            XCTAssertTrue(entry.sources.contains { $0.path == expectedPath })
            docs.chat.reset()
            XCTAssertEqual(DocsLibrary(preferences: preferences).recentQuestions.entries.first?.id, entry.id)
        }
    }

    func testMissingReaderIndexAsksForRefresh() {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        XCTAssertThrowsError(try DocsChat.request(.codex, Data(), index: missing)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Click Refresh in Docs"))
        }
    }

    func testExistingEntryCanBeReviewedForRepositoryDocs() async throws {
        let suite = "recent-proposal-" + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let store = RecentQuestions(preferences: prefs, library: "fixture")
        let source = DocsChat.Source(id: "guide", title: "demo · docs/guide.md", path: "repositories/repo-demo/docs/page-guide/")
        try store.save(.init(question: "Where do I start?", summary: "Start with setup.", suggestion: ""),
                       sources: [source], provider: .cortex)
        let original = try XCTUnwrap(store.entries.first)
        XCTAssertNil(original.documentationReviewed)
        let chat = DocsChat(recentQuestions: store) { provider, _ in
            XCTAssertEqual(provider, .cortex)
            return .init(answer: "Start with setup.", sources: [source],
                         learning: .init(question: "Where does setup begin?", summary: "Start with setup.", suggestion: "",
                                         documentation: .init(path: source.path, reason: "Collect the scattered steps."),
                                         documentationReviewed: true))
        }
        try await chat.reassessDocumentation(original)
        let reopened = RecentQuestions(preferences: prefs, library: "fixture")
        XCTAssertEqual(reopened.entries.map(\.id), [original.id])
        XCTAssertEqual(reopened.entries.first?.documentation?.path, source.path)
        XCTAssertNil(reopened.entries.first?.savedFile)
        try reopened.finishDocumentation(original.id)
        XCTAssertEqual(reopened.entries.first?.dismissedDocumentation, true)
    }

    func testReviewSurvivesResetAndDeduplicatesRelatedQuestions() async throws {
        let suite = "recent-questions-" + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let store = RecentQuestions(preferences: prefs, library: "fixture")
        let source = DocsChat.Source(id: "one", title: "Guide", path: "standards/testing/", fragment: "setup")
        let chat = DocsChat(recentQuestions: store) { _, data in
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(payload["learn"] as? Bool, true)
            let recent = try XCTUnwrap(payload["recent"] as? [[String: String]])
            return .init(answer: "Read the setup section.", sources: [source],
                         learning: .init(question: recent.isEmpty ? "Where is setup?" : "Where is the setup guide?",
                                         summary: "Setup is in the testing guide.", suggestion: "Which checks run?",
                                         replaces: recent.first?["id"]))
        }
        for question in ["Where is it?", "Where was that setup guide?"] {
            chat.draft = question
            chat.submit()
            while chat.asking { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(chat.messages.last?.saved == true)
            chat.reset()
            XCTAssertEqual(store.entries.count, 1)
            try store.dismiss(XCTUnwrap(store.entries.first))
        }
        let reopened = RecentQuestions(preferences: prefs, library: "fixture")
        let entry = try XCTUnwrap(reopened.entries.first)
        XCTAssertEqual(entry.question, "Where is the setup guide?")
        XCTAssertEqual(entry.sources.first?.fragment, "setup")
        XCTAssertEqual(entry.dismissed, entry.suggestion)
        XCTAssertTrue(reopened.context(for: .cortex).isEmpty)
    }

    func testSendsFollowUpsOnlyToTheSelectedProvider() async throws {
        let chat = DocsChat(run: { provider, body in
            let request = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let history = try XCTUnwrap(request["history"] as? [[String: String]])
            let question = try XCTUnwrap(request["question"] as? String)
            XCTAssertEqual(history.count, question == "Follow-up" ? 2 : 0)
            let target = request["previousFunction"] as? [String: String]
            XCTAssertEqual(target, question == "Follow-up" ? ["repo": "demo", "path": "checks.py", "name": "allowed"] : nil)
            XCTAssertEqual(request["currentSource"] as? String, question == "Follow-up" ? "standards/testing/" : nil)
            XCTAssertEqual(provider, question == "Cortex question" ? .cortex : .codex)
            return .init(answer: "Answer for \(question)", sources: [
                .init(id: "testing", title: "Testing and QA", path: "standards/testing/")
            ], codeTarget: .init(repo: "demo", path: "checks.py", name: "allowed"))
        })
        for question in ["First question", "Follow-up", "Cortex question"] {
            if question == "Cortex question" { chat.provider = .cortex }
            chat.draft = question
            chat.submit(currentSource: question == "Follow-up" ? "standards/testing/" : nil)
            for _ in 0..<100 {
                if !chat.asking { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(chat.asking)
            XCTAssertEqual(chat.messages.last?.text, "Answer for \(question)")
            XCTAssertEqual(chat.messages.last?.sources.first?.id, "testing")
        }
        chat.reset()
        XCTAssertTrue(chat.messages.isEmpty)
    }
}
