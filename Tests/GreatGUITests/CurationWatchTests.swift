import Foundation
import XCTest
@testable import GreatGUI

@MainActor
final class CurationWatchTests: XCTestCase {
    func testBackgroundRemindersFollowTheCheckoutAndSurviveRelaunch() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        let drafts = root.appending(path: ".ds/captures")
        let archive = drafts.appending(path: "flushed")
        try fm.createDirectory(at: archive, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let registration = root.appending(path: "test.toml")
        try Data().write(to: registration)
        let id = registration.path
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        func git(_ arguments: [String]) {
            let result = UpdateCheck.git(["-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false",
                                          "-c", "user.name=Test", "-c", "user.email=test@example.invalid"] + arguments, in: root, timeout: 5)
            XCTAssertEqual(result.status, 0)
        }
        func wait(_ condition: () -> Bool) async throws {
            let limit = Date().addingTimeInterval(5)
            while !condition() {
                guard Date() < limit else { throw DocsBuild.Failure(message: "Timed out waiting for the curation watcher") }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        git(["init", "-q"])
        let watch = CurationWatch(preferences: prefs)
        watch.start(every: .milliseconds(40))
        XCTAssertFalse(watch.isWatching(id))
        watch.set(id, folder: root.path)
        try await wait { watch.status[id] != nil }
        XCTAssertEqual(watch.pendingCount, 0)
        let file = drafts.appending(path: "lesson.md")
        try Data().write(to: file)
        try fm.createSymbolicLink(at: drafts.appending(path: "linked.md"), withDestinationURL: file)
        try await wait { watch.status[id]?.drafts == 1 }
        git(["commit", "--allow-empty", "-qm", "A project change"])
        try await wait { watch.changedHead(id) != nil }
        XCTAssertEqual(watch.pendingCount, 1)
        try fm.moveItem(at: file, to: archive.appending(path: "lesson.md"))
        try await wait { watch.status[id]?.drafts == 0 }
        XCTAssertEqual(watch.pendingCount, 1)
        watch.markReviewed(id)
        XCTAssertEqual(watch.pendingCount, 0)
        let reopened = CurationWatch(preferences: prefs)
        XCTAssertTrue(reopened.isWatching(id))
        await reopened.scan()
        XCTAssertEqual(reopened.pendingCount, 0)
        watch.set(id, folder: nil)
        try Data().write(to: file)
        await watch.scan()
        XCTAssertNil(watch.status[id])
        XCTAssertFalse(CurationWatch(preferences: prefs).isWatching(id))
    }
}
