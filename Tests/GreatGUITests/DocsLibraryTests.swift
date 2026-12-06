import Foundation
import Registry
import XCTest
@testable import GreatGUI

@MainActor
final class DocsLibraryTests: XCTestCase {
    func testProductionCheckServerReadsFreshReceiptsAndRejectsOtherFiles() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let checks = cache.appending(path: "infra-checks")
        try FileManager.default.createDirectory(at: checks, withIntermediateDirectories: true)
        let server = try DocsServer(site: cache.appending(path: "site"))
        let url = try await server.start().appending(path: "_infra-checks")
        let key = String(repeating: "e", count: 64)
        func get(_ name: String) async throws -> (Int?, Data) {
            let (data, response) = try await URLSession.shared.data(from: url.appending(path: name))
            return ((response as? HTTPURLResponse)?.statusCode, data)
        }
        let file = checks.appending(path: key + ".json")
        let missing = try await get(key + ".json")
        XCTAssertEqual(missing.0, 404)
        for value in ["first", "next"] {
            try Data(value.utf8).write(to: file, options: .atomic)
            let (status, data) = try await get(key + ".json")
            XCTAssertEqual(status, 200)
            XCTAssertEqual(data, Data(value.utf8))
        }
        try FileManager.default.removeItem(at: file)
        let lock = checks.appending(path: key + ".lock")
        try Data().write(to: lock)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: lock)
        for name in [key + ".lock", key + ".json"] {
            let (status, _) = try await get(name)
            XCTAssertEqual(status, 404)
        }
        withExtendedLifetime(server) {}
    }

    func testWatchCatchesEditsDuringBuildAndStopsAfterLeavingReader() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let site = cache.appending(path: "site")
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let source = cache.appending(path: "plan.md")
        let versions = site.appending(path: ".repository-markdown-versions.json")
        try Data(#"[["repositories/repo-demo/overview","demo",""]]"#.utf8).write(to: site.appending(path: ".repository-sources.json"))
        try Data("one".utf8).write(to: source)
        try Data("one".utf8).write(to: site.appending(path: "index.html"))
        try JSONEncoder().encode(["demo": "one"]).write(to: versions)
        let staged = cache.appending(path: "staged")
        let finish = DispatchSemaphore(value: 0)
        defer { finish.signal() }
        let docs = DocsLibrary(cache: cache, rebuild: { _ in
            let content = try String(contentsOf: source, encoding: .utf8)
            if content == "two" {
                try Data().write(to: staged)
                guard finish.wait(timeout: .now() + 5) == .success else { throw CancellationError() }
            }
            try JSONEncoder().encode(["demo": content]).write(to: versions)
            try Data(content.utf8).write(to: site.appending(path: "index.html"))
        })
        let watch = Task {
            await docs.watchReader(catalog: {
                .init(workspace: cache.path, entries: [.init(name: "demo", path: "demo", folder: nil)],
                      markdownVersions: ["demo": try String(contentsOf: source, encoding: .utf8)])
            }, interval: .milliseconds(40))
        }
        defer { watch.cancel() }
        try await waitFor { docs.url != nil }
        XCTAssertEqual(docs.revision, 0)
        try Data("two".utf8).write(to: source)
        try await waitFor { FileManager.default.fileExists(atPath: staged.path) }
        try Data("three".utf8).write(to: source)
        finish.signal()
        try await waitFor { docs.revision == 2 && !docs.building }
        let home = try await read(try XCTUnwrap(docs.url))
        XCTAssertEqual(home.body, "three")
        watch.cancel()
        await watch.value
        try Data("four".utf8).write(to: source)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(docs.revision, 2)
    }

    func testDocsHomeReconcilesCachedAndExternallyChangedRegistrations() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let site = cache.appending(path: "site")
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let registry = cache.appending(path: "registrations.json")
        let build: DocsLibrary.Builder = { _ in
            let names = try JSONDecoder().decode([String].self, from: Data(contentsOf: registry))
            let rows = names.map { ["repositories/repo-" + $0 + "/overview", $0, ""] }
            try JSONEncoder().encode(rows).write(to: site.appending(path: ".repository-sources.json"))
            try names.joined(separator: " ").write(to: site.appending(path: "index.html"), atomically: true, encoding: .utf8)
        }
        try JSONEncoder().encode(["tools"]).write(to: registry)
        try build(cache)
        let docs = DocsLibrary(cache: cache, rebuild: build)
        func openHome() async {
            docs.openReader()
            await docs.reconcileReader {
                let names = try JSONDecoder().decode([String].self, from: Data(contentsOf: registry))
                return .init(workspace: cache.path, entries: names.map { .init(name: $0, path: $0, folder: nil) })
            }
        }

        // The registration happened while the app was closed. There is no in-memory change notice.
        try JSONEncoder().encode(["tools", "reports"]).write(to: registry)
        await openHome()
        try await waitFor { docs.url != nil && !docs.building }
        let url = try XCTUnwrap(docs.url)
        let home = try await read(url)
        XCTAssertEqual(home.body, "tools reports")
        XCTAssertEqual(docs.revision, 1)

        await openHome()
        XCTAssertFalse(docs.building)
        XCTAssertEqual(docs.revision, 1)
        try JSONEncoder().encode(["reports"]).write(to: registry)
        await openHome()
        try await waitFor { !docs.building }
        let updated = try await read(url)
        XCTAssertEqual(updated.body, "reports")
        XCTAssertEqual(docs.revision, 2)
        await docs.reconcileReader { throw DocsBuild.Failure(message: "Registry unavailable") }
        XCTAssertFalse(docs.building)
        XCTAssertEqual(docs.url, url)
    }

    func testRepositoryReaderResolvesFullPathsAcrossBuildsWithoutMovingMainReader() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let site = cache.appending(path: "site")
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        try Data().write(to: site.appending(path: "index.html"))
        let index = site.appending(path: ".repository-sources.json")
        let nested = "docs/operations/season one/checks/README.md"
        let first = "repositories/repo-demo/docs/page-readme-a"
        let second = "repositories/repo-demo/docs/page-readme-b"
        let other = "repositories/repo-peer/docs/page-readme-b"
        let initial = [[first, "demo · README.md", ""], [other, "peer · " + nested, ""]]
        try JSONEncoder().encode(initial).write(to: index)
        let docs = DocsLibrary(cache: cache, rebuild: { _ in
            try JSONEncoder().encode(initial + [[second, "demo · " + nested, ""]]).write(to: index)
        })
        docs.openSource("standards/testing/", fragment: "setup")
        try await waitFor { docs.url != nil }
        let base = try XCTUnwrap(docs.url)
        let mainPage = try XCTUnwrap(docs.pageURL)
        XCTAssertEqual(docs.repositoryPageURL(in: "demo", file: "README.md"), base.appending(path: first + "/"))
        XCTAssertNil(docs.repositoryPageURL(in: "demo", file: nested))
        XCTAssertEqual(docs.repositoryPageURL(in: "peer", file: nested), base.appending(path: other + "/"))
        docs.refresh()
        try await waitFor { !docs.building }
        XCTAssertEqual(docs.repositoryPageURL(in: "demo", file: nested), base.appending(path: second + "/"))
        XCTAssertEqual(docs.pageURL, mainPage)
    }

    func testCodeCitationResolvesToEditorLineInsideCheckout() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let repo = root.appending(path: "checkout")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = repo.appending(path: "a # file.ts")
        try "function a() {}".write(to: file, atomically: true, encoding: .utf8)
        var source = DocsChat.Source(id: "code-test", title: "Demo", path: "repositories/repo-demo/overview/",
                                     file: file.lastPathComponent, line: 7)
        let url = try RepositoryLibrary.editorURL(for: source, in: repo)
        XCTAssertEqual(url.scheme, "vscode")
        XCTAssertEqual(url.host, "file")
        XCTAssertEqual(url.path(percentEncoded: false), file.resolvingSymlinksInPath().path + ":7")
        XCTAssertNil(url.fragment)
        let outside = root.appending(path: "outside.ts")
        try Data().write(to: outside)
        try FileManager.default.createSymbolicLink(at: repo.appending(path: "link.ts"), withDestinationURL: outside)
        for path in ["link.ts", "../outside.ts", outside.path, "missing.ts"] {
            source.file = path
            XCTAssertThrowsError(try RepositoryLibrary.editorURL(for: source, in: repo))
        }
    }

    func testOpenAndRefreshKeepServingLastSuccessfulBuild() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("docs-test-\(UUID())", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        let revision = root.appendingPathComponent("revision")
        let builder = root.appendingPathComponent("builder.sh")
        try """
        set -eu
        content="$(cat \(Registry.shellQuote(revision.path)))"
        mkdir -p "$1/standards/testing" "$1/assets"
        printf '%s' "$content" > "$1/index.html"
        [ "$content" != "broken" ] || { echo "fixture build failure" >&2; exit 3; }
        printf 'Testing and QA' > "$1/standards/testing/index.html"
        printf 'const loaded = true;' > "$1/assets/site.js"
        ln -s \(Registry.shellQuote(revision.path)) "$1/escape.txt"
        """.write(to: builder, atomically: true, encoding: .utf8)
        try "first".write(to: revision, atomically: true, encoding: .utf8)
        var opened: [URL] = []
        let docs = DocsLibrary(cache: cache, rebuild: {
            try DocsBuild.rebuild(in: $0, command: "exec /bin/sh " + Registry.shellQuote(builder.path))
        }, openURL: { opened.append($0); return true })

        docs.openReader()
        try await waitFor { docs.url != nil }
        XCTAssertTrue(opened.isEmpty)
        let url = try XCTUnwrap(docs.url)
        XCTAssertEqual(url.host, "127.0.0.1")
        let first = try await read(url)
        XCTAssertEqual(first.body, "first")
        let standard = try await read(url.appendingPathComponent("standards/testing"))
        XCTAssertEqual(standard.body, "Testing and QA")
        let standardURL = url.appending(path: "standards/testing/")
        docs.openSource("standards/testing/")
        XCTAssertTrue(docs.showingChat)
        XCTAssertEqual(docs.pageURL, standardURL)
        XCTAssertEqual(docs.navigationRevision, 1)
        docs.observePage(standardURL)
        XCTAssertEqual(docs.currentSource, "standards/testing/")
        docs.observePage(URL(string: "https://example.invalid/standards/testing/"))
        XCTAssertNil(docs.currentSource)
        let repoPath = "repositories/repo-demo/docs/page-guide-123abc/"
        docs.openSource(repoPath)
        docs.observePage(url.appending(path: repoPath))
        XCTAssertEqual(docs.currentSource, repoPath)
        XCTAssertEqual(docs.currentRepository, "demo")
        docs.openSource(repoPath, fragment: "branch roles")
        let sectionURL = try XCTUnwrap(docs.pageURL)
        XCTAssertEqual(sectionURL.fragment(percentEncoded: false), "branch roles")
        docs.observePage(sectionURL)
        XCTAssertEqual(docs.currentSource, repoPath)
        docs.openSource(repoPath)
        XCTAssertNil(docs.pageURL?.fragment)
        docs.openSource("repositories/repo-demo/../escape/")
        XCTAssertEqual(docs.pageURL, url.appending(path: repoPath))
        docs.observePage(url)
        let script = try await read(url.appendingPathComponent("assets/site.js"))
        XCTAssertEqual(script.type, "text/javascript")
        let escaped = try await read(url.appendingPathComponent("escape.txt"))
        XCTAssertEqual(escaped.code, 404)

        let second = DocsLibrary(cache: cache, rebuild: { _ in throw DocsBuild.Failure(message: "cache should be reused") },
                                 openURL: { _ in true })
        second.openReader()
        try await waitFor { second.url != nil }
        XCTAssertNotEqual(second.url?.port, url.port)

        try "second".write(to: revision, atomically: true, encoding: .utf8)
        docs.refresh()
        try await waitFor { !docs.building }
        XCTAssertEqual(docs.note?.ok, true)
        XCTAssertEqual(docs.url, url)
        XCTAssertEqual(docs.revision, 2)
        let refreshed = try await read(url)
        XCTAssertEqual(refreshed.body, "second")

        try "broken".write(to: revision, atomically: true, encoding: .utf8)
        docs.refresh()
        try await waitFor { !docs.building }
        XCTAssertEqual(docs.note?.ok, false)
        XCTAssertTrue(docs.note?.fix.contains("fixture build failure") == true)
        let retained = try await read(url)
        XCTAssertEqual(retained.body, "second")
        XCTAssertEqual(docs.revision, 2)
        docs.openInBrowser()
        XCTAssertEqual(opened, [url])
    }

    private func read(_ url: URL) async throws -> (body: String, code: Int, type: String?) {
        let (data, response) = try await URLSession.shared.data(from: url)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        return (String(decoding: data, as: UTF8.self), http.statusCode, http.value(forHTTPHeaderField: "Content-Type"))
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw DocsBuild.Failure(message: "Timed out waiting for the docs library")
    }
}
