import AppKit
import XCTest
@testable import GreatGUI

@MainActor
final class TerminalPaneTests: XCTestCase {
    func testWikiCLIsReceiveTerminalInputInTheVaultAfterLogin() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let vault = WikiVault(root: root.appending(path: "Reader's wiki"))
        try vault.prepareAgentDirectory()
        let guide = vault.root.appending(path: "AGENTS.md")
        XCTAssertTrue(try String(contentsOf: guide, encoding: .utf8).contains("SCHEMA.md"))
        try "My wiki rules".write(to: guide, atomically: true, encoding: .utf8)
        try vault.prepareAgentDirectory()
        XCTAssertEqual(try String(contentsOf: guide, encoding: .utf8), "My wiki rules")
        try "cd /; export PATH=\"$ZDOTDIR:/usr/bin:/bin\"".write(to: root.appending(path: ".zlogin"), atomically: true, encoding: .utf8)
        for cli in DocsChat.Provider.allCases {
            let program = root.appending(path: cli.rawValue)
            try """
            #!/bin/sh
            test -t 0 && test -t 1 && test -f SCHEMA.md && test "$#" = 0 || exit 9
            read -r note
            printf '%s\\n' "$note" >"wiki/\(cli.title) note.md"
            printf 'Filed from \(cli.title)\\n'
            """.write(to: program, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            let run = AppModel.RunState(name: cli.title, run: "", cwd: vault.root.path, interactive: true, env: ["ZDOTDIR": root.path])
            let done = expectation(description: cli.title + " wrote a page")
            let pane = TerminalPane(run: run, theme: .dark, mode: .wikiCLI(cli, root: vault.root)) { code in
                XCTAssertEqual(code, 0)
                done.fulfill()
            }
            let coordinator = pane.makeCoordinator()
            let terminal = pane.makeTerminal(coordinator: coordinator, initialSize: NSSize(width: 680, height: 310), shell: "/bin/zsh")
            defer { terminal.terminate() }
            terminal.send(txt: "Changes from the terminal\n")
            await fulfillment(of: [done], timeout: 8)
            XCTAssertTrue(String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("Filed from " + cli.title))
            XCTAssertEqual(try vault.load().page(cli.title + " note")?.body, "Changes from the terminal\n")
            withExtendedLifetime(coordinator) {}
        }
    }

    func testHelperKeepsPersonalInstructionsAndUsesItsOwnWorkingDirectory() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let scratch = ScratchSession(directory: "/tmp")
        scratch.openHelper(in: folder)
        let first = try XCTUnwrap(scratch.helper, scratch.helperError ?? "")
        XCTAssertEqual(first.directory, folder.path)
        let guide = folder.appendingPathComponent("AGENTS.md")
        XCTAssertTrue(try String(contentsOf: guide, encoding: .utf8).contains("great-gui tools update codex --json"))
        try "My instructions".write(to: guide, atomically: true, encoding: .utf8)
        scratch.helper = nil
        scratch.openHelper(in: folder)
        let next = try XCTUnwrap(scratch.helper)
        XCTAssertNotEqual(first.id, next.id)
        XCTAssertEqual(try String(contentsOf: guide, encoding: .utf8), "My instructions")
        scratch.helperEnded(127, id: first.id)
        XCTAssertNil(scratch.helperExit)
        scratch.helperEnded(127, id: next.id)
        XCTAssertTrue(scratch.helperExit?.contains("Tools") == true)
    }

    func testHelperLaunchesInteractiveCodexOnTheTerminal() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let scratch = ScratchSession()
        scratch.openHelper(in: root.appendingPathComponent("helper folder"))
        let helper = try XCTUnwrap(scratch.helper, scratch.helperError ?? "")
        // The login shell sees a disposable executable. No provider or account is needed.
        let stub = root.appendingPathComponent("codex")
        let program = """
        #!/bin/sh
        test -t 0 && test -t 1 && test "$1" = --no-alt-screen && test -f AGENTS.md || exit 12
        read -r answer
        printf 'helper received %s\\n' "$answer"
        """
        try program.write(to: stub, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        try "export PATH=\"$ZDOTDIR:$PATH\"".write(to: root.appendingPathComponent(".zlogin"), atomically: true, encoding: .utf8)
        let run = AppModel.RunState(name: "Codex Helper", run: "", cwd: helper.directory, interactive: true,
                                    env: ["ZDOTDIR": root.path, "PATH": root.path + ":/usr/bin:/bin"])
        let exited = expectation(description: "interactive Codex returned")
        let pane = TerminalPane(run: run, theme: .dark, mode: .helper) { code in
            XCTAssertEqual(code, 0)
            exited.fulfill()
        }
        let coordinator = pane.makeCoordinator()
        let terminal = pane.makeTerminal(coordinator: coordinator, initialSize: NSSize(width: 800, height: 410), shell: "/bin/zsh")
        defer { terminal.terminate() }
        terminal.send(txt: "test question\n")
        await fulfillment(of: [exited], timeout: 8)
        XCTAssertTrue(String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("helper received test question"))
        XCTAssertTrue(scratch.steps.isEmpty)
        withExtendedLifetime(coordinator) {}
    }

    func testFastEchoWaitsForWindowAndKeepsOutput() async {
        let exited = expectation(description: "echo exited")
        let run = AppModel.RunState(name: "tools", run: "echo demo-echo updated", cwd: nil, interactive: true)
        let pane = TerminalPane(run: run, theme: .dark) { code in
            XCTAssertEqual(code, 0)
            exited.fulfill()
        }
        let coordinator = pane.makeCoordinator()
        let terminal = pane.makeTerminal(coordinator: coordinator)
        XCTAssertFalse(terminal.process.running, "The shell must wait for the terminal to be laid out in a window")

        let frame = NSRect(x: 0, y: 0, width: 680, height: 310)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        terminal.frame = frame
        window.contentView = terminal
        await fulfillment(of: [exited], timeout: 5)
        XCTAssertTrue(String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("demo-echo updated"))
        withExtendedLifetime((window, coordinator)) {}
    }
}
