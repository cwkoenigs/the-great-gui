import XCTest
import AppKit
import SwiftUI
import SwiftTerm
import Registry
import Scheduler
import Secrets
@testable import GreatGUI

/// The app's model and its command line, without a window, the real Keychain service, or launchd.
@MainActor
final class GreatGUITests: XCTestCase {
    private var dir: URL!

    func testUpdateRelaunchStartsANewInstanceWithItsOwnConfiguration() {
        let overrides = [
            "GREAT_GUI_REGISTRY": "/tmp/demo registry/commands.toml",
            "GREAT_GUI_TEAM": "/tmp/demo/team",
            "GREAT_GUI_HISTORY": "/tmp/demo/history.json",
            "GREAT_GUI_KEYCHAIN_SERVICE": "demo.keychain",
            "GREAT_GUI_AGENTS": "/tmp/demo/agents",
            "GREAT_GUI_AGENT_PREFIX": "demo.",
            "GREAT_GUI_LOGS": "/tmp/demo/logs",
            "GREAT_GUI_SCHEDULER_STATE": "/tmp/demo/scheduler.json",
            "GREAT_GUI_SKILL_DIRS": "/tmp/demo/skills",
            "GREAT_GUI_SHELL": "/bin/zsh",
            "PATH": "/tmp/demo/bin:/usr/bin",
            "SHELL": "/bin/zsh",
        ]
        let environment = overrides.merging(["GREAT_GUI_UPDATE_FROM_APP": "1", "EXAMPLE_TOKEN": "placeholder"]) { current, _ in current }
        let configuration = AppModel.relaunchConfiguration(environment: environment)
        XCTAssertTrue(configuration.createsNewApplicationInstance)
        XCTAssertEqual(configuration.environment, overrides)
    }

    func testDependencyUpdateRunsFromSettingsAndKeepsFailureVisible() async throws {
        let m = try model("")
        let source = dir.appending(path: "code checkout").path
        m.dependencySources = ["ds-code": source]
        // Exercise the same Make target in a disposable checkout, with a controlled build failure.
        try "update-dependencies:\n\t@echo 'Demo renderer build stopped'\n\t@exit 7\n"
            .write(to: dir.appending(path: "Makefile"), atomically: true, encoding: .utf8)
        m.update(.dependencies, in: dir)
        let run = try XCTUnwrap(m.run)
        XCTAssertEqual(run.run, "make update-dependencies")
        let data = Data(try XCTUnwrap(run.env["GREAT_GUI_DEPENDENCY_SOURCES"]).utf8)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: data), ["ds-code": source])
        m.update(.app, in: dir)
        m.startAsIs(name: "another command", run: "echo other", interactive: false)
        m.dismissRun()
        XCTAssertEqual(m.run?.id, run.id)
        try await waitFor { m.run?.isDone == true }
        XCTAssertEqual(m.updateAction, .dependencies)
        XCTAssertFalse(m.relaunching)
        XCTAssertNotEqual(m.history.first?.code, 0)
        XCTAssertTrue(String(decoding: try XCTUnwrap(run.terminalSession).terminal.getBufferAsData(),
                             as: UTF8.self).contains("Demo renderer build stopped"))
        m.closeUpdate()
        XCTAssertNil(m.updateAction)
    }

    func testDependencySourcesReplay() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let mode = env["GREAT_GUI_DEPENDENCY_REPLAY"] else {
            throw XCTSkip("Run scripts/dependencies-demo.command for the completed update.")
        }
        let m = try model("")
        XCTAssertEqual(m.dependencySources["ds-code"], "https://example.invalid/tools/ds-code.git")
        XCTAssertNotNil(InternalApps.installed().updatedAt)
        let app = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 280),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Settings · Completed dependency update"
        window.contentView = NSHostingView(rootView: DependencySettings(palette: Palette(scheme: .dark))
            .padding(20).preferredColorScheme(.dark).environment(m))
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(250))
        if mode == "open" {
            app.activate()
            while window.isVisible {
                while let event = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                app.updateWindows()
                try await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("great-gui-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// A model over the text given, with a team file beside it when one is given. Nothing real is reachable.
    private func model(_ registry: String, team: String? = nil, preferences: UserDefaults = .standard) throws -> AppModel {
        let url = dir.appendingPathComponent("commands.toml")
        try registry.write(to: url, atomically: true, encoding: .utf8)
        let teamURL = dir.appendingPathComponent("team/commands.toml")
        if let team {
            try FileManager.default.createDirectory(at: teamURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try team.write(to: teamURL, atomically: true, encoding: .utf8)
        }
        return AppModel(registryURL: url, teamURL: teamURL, store: HistoryStore(url: dir.appendingPathComponent("history.json")),
                        secrets: SecretStore(service: "com.cwkoenigs.the-great-gui.tests.model"),
                        scheduler: Snapshot.inertScheduler(in: dir), watch: false, preferences: preferences)
    }

    func testRememberedSnowflakeProfileCanBeReusedByHeadlessCommands() async throws {
        let suite = "great-gui-profile-tests-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let m = try model("", preferences: preferences)
        m.snowflakeProfile = "example-keypair"
        XCTAssertEqual(try model("", preferences: preferences).snowflakeProfile, "example-keypair")

        let isolated = AppModel(registryURL: dir.appendingPathComponent("other.toml"),
                                store: HistoryStore(url: dir.appendingPathComponent("other-history.json")),
                                secrets: SecretStore(service: "com.cwkoenigs.the-great-gui.tests.model"),
                                scheduler: Snapshot.inertScheduler(in: dir, registryURL: dir.appendingPathComponent("other.toml")), watch: false, preferences: preferences)
        XCTAssertTrue(isolated.snowflakeEnvironment.isEmpty)

        m.openNewCommand()
        XCTAssertTrue(m.draft.env.isEmpty)
        m.draft.name = "profile-check"
        m.draft.run = "printf '%s\\n' \"$SNOWFLAKE_DEFAULT_CONNECTION_NAME\""
        m.draft.env = "CHECK=kept"
        m.useSnowflakeProfileInDraft()
        m.saveDraft()
        let saved = try XCTUnwrap(m.registry?.command(named: "profile-check"))
        XCTAssertEqual(saved.env[AppModel.snowflakeProfileVariable], .literal("example-keypair"))
        XCTAssertEqual(saved.env["CHECK"], .literal("kept"))
        m.runSelected()
        try await waitFor { m.run?.isDone == true }
        XCTAssertEqual(m.run?.lines, ["example-keypair"])
    }

    func testCredentialProfileSetupReuseRotationAndChecks() async throws {
        let suite = "great-gui-credentials-tests-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = SecretStore(service: suite)
        let registry = dir.appendingPathComponent("credentials.toml")
        let history = HistoryStore(url: dir.appendingPathComponent("credential-history.json"))
        let name = "fixture-token"
        defer {
            try? store.delete(name)
            preferences.removePersistentDomain(forName: suite)
        }
        try "".write(to: registry, atomically: true, encoding: .utf8)
        let m = AppModel(registryURL: registry, store: history, secrets: store,
                         scheduler: Snapshot.inertScheduler(in: dir, registryURL: registry), watch: false, preferences: preferences)
        m.openSecretSheet(named: name)
        m.newSecretValue = "fixture8"
        m.saveSecretFromSheet()
        XCTAssertTrue(store.exists(name))

        let profiles = m.credentialProfiles
        profiles.open()
        profiles.draft.label = "Example API"
        profiles.draft.destination = "api.example.com"
        profiles.draft.bindings = "API_TOKEN=fixture8"
        XCTAssertFalse(profiles.save())
        XCTAssertFalse(profiles.note?.text.contains("fixture8") ?? true)
        profiles.draft.bindings = "API_TOKEN=keychain:\(name)"
        profiles.draft.checkCommand = "test \"${#API_TOKEN}\" -eq 8"
        XCTAssertTrue(profiles.save())
        let profile = try XCTUnwrap(profiles.entries.first)
        let reloaded = CredentialProfiles(registryURL: registry, service: store.service, preferences: preferences)
        XCTAssertEqual(reloaded.entries, [profile])
        XCTAssertTrue(CredentialProfiles(registryURL: registry, service: suite + ".other", preferences: preferences).entries.isEmpty)

        profiles.check(profile, files: [], secrets: store)
        try await waitFor { profiles.checking == nil }
        XCTAssertEqual(profiles.results[profile.id]?.text, "Live check passed")
        XCTAssertTrue(history.load().isEmpty)

        let commands = ["first-check", "second-check"]
        for command in commands {
            m.openNewCommand()
            m.draft.name = command
            m.draft.run = "printf '%s\\n' \"${#API_TOKEN}\""
            m.useCredentialProfileInDraft(profile)
            m.saveDraft()
            XCTAssertEqual(m.registry?.command(named: command)?.env["API_TOKEN"], .keychain(name))
            m.runSelected()
            try await waitFor { m.run?.isDone == true }
            XCTAssertEqual(m.run?.lines, ["8"])
        }

        m.openSecretSheet(named: name, rotating: true)
        m.newSecretValue = "rotated-value"
        m.saveSecretFromSheet()
        XCTAssertNil(profiles.results[profile.id])
        for command in commands {
            m.select(command)
            m.runSelected()
            try await waitFor { m.run?.isDone == true }
            XCTAssertEqual(m.run?.lines, ["13"])
        }
        profiles.check(profile, files: [], secrets: store)
        try await waitFor { profiles.checking == nil }
        XCTAssertEqual(profiles.results[profile.id]?.text, "Live check failed (exit 1)")

        var missing = profile
        missing.bindings = "API_TOKEN=keychain:missing-fixture"
        profiles.check(missing, files: [], secrets: store)
        try await waitFor { profiles.checking == nil }
        XCTAssertTrue(profiles.results[profile.id]?.text.contains("missing-fixture") ?? false)
        let saved = try String(contentsOf: registry, encoding: .utf8)
        XCTAssertFalse(saved.contains("fixture8"))
        XCTAssertFalse(saved.contains("rotated-value"))
    }

    func testCredentialProfileDistinguishesEnvInjectionFromRequiredFile() async throws {
        let suite = "great-gui-credential-file-tests-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = SecretStore(service: suite)
        let name = "fixture-env"
        defer {
            try? store.delete(name)
            preferences.removePersistentDomain(forName: suite)
        }
        _ = try store.set(name, value: "FIXTURE_ENV=fixture\n")
        let uri = dir.appendingPathComponent("fixture.env")
        let file = SecretFile(name: name, path: uri.path)
        let profiles = CredentialProfiles(registryURL: dir.appendingPathComponent("other.toml"),
                                          service: suite, preferences: preferences)
        var profile = CredentialProfile(label: "Test file", destination: "Test client", file: name,
                                        checkCommand: "test -n \"$FIXTURE_ENV\"")
        profiles.check(profile, files: [file], secrets: store)
        try await waitFor { profiles.checking == nil }
        XCTAssertEqual(profiles.results[profile.id]?.text, "Live check passed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: uri.path))

        profile.fileUse = .localFile
        profiles.check(profile, files: [file], secrets: store)
        try await waitFor { profiles.checking == nil }
        XCTAssertEqual(profiles.results[profile.id]?.text, "Credential file fixture-env is not on this Mac")
        XCTAssertFalse(FileManager.default.fileExists(atPath: uri.path))
    }

    func testTerminalNavigationPreservesOutputAndOnlyRunStartsAnotherShell() async throws {
        let m = try model("""
            [[command]]
            name = "counter"
            interactive = true
            cwd = "\(dir.path)"
            run = "echo turn >> turns.txt && echo finished"
            """)
        m.select("counter")
        m.runSelected()
        try await waitFor { m.run?.isDone == true }
        let first = try XCTUnwrap(m.run?.terminalSession)
        let command = try XCTUnwrap(m.selectedCommand)
        let frame = NSRect(x: 0, y: 0, width: 900, height: 740)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: CommandDetail(command: command).environment(m))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        try await waitFor { first.terminal.window === window }
        m.detailTab = .history
        try await waitFor { first.terminal.window == nil }
        m.detailTab = .terminal
        try await waitFor { first.terminal.window === window }
        XCTAssertTrue(String(decoding: first.terminal.getBufferAsData(), as: UTF8.self).contains("finished"))
        let second = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        let host = CommandTerminalPane.Host(frame: frame)
        second.contentView = host
        defer { second.orderOut(nil) }
        host.display(first, theme: .dark)
        XCTAssertTrue(first.terminal.window === window)
        let transfer = try XCTUnwrap(host.subviews.compactMap { $0 as? NSButton }.first)
        transfer.performClick(nil)
        XCTAssertTrue(first.terminal.window === second)
        XCTAssertTrue(String(decoding: first.terminal.getBufferAsData(), as: UTF8.self).contains("finished"))
        let turns = dir.appendingPathComponent("turns.txt")
        XCTAssertEqual(try String(contentsOf: turns, encoding: .utf8), "turn\n")
        m.runSelected()
        try await waitFor { m.run?.isDone == true && m.run?.terminalSession?.terminal.window === window }
        XCTAssertFalse(m.run?.terminalSession === first)
        XCTAssertEqual(try String(contentsOf: turns, encoding: .utf8), "turn\nturn\n")
        XCTAssertEqual(m.history.map(\.name), ["counter", "counter"])
    }

    func testExitFromReplacedProcessCannotFinishTheNewTerminalRun() async throws {
        let m = try model("")
        let marker = dir.appendingPathComponent("release-first").path
        m.startAsIs(name: "first", run: "while [ ! -f '\(marker)' ]; do sleep 0.05; done; exit 17", interactive: false)
        m.startAsIs(name: "second", run: "read -r answer; echo finished", interactive: true)
        let session = try XCTUnwrap(m.run?.terminalSession)
        try Data().write(to: URL(fileURLWithPath: marker))
        // Let the first process exit while the second is still waiting for input.
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(m.run?.status, .running)
        session.terminal.send(txt: "done\n")
        try await waitFor { m.run?.isDone == true }
        XCTAssertEqual(m.history.filter { $0.name == "second" }.map(\.code), [0])
    }

    private func useTemporaryLoginShell() throws {
        let env = ProcessInfo.processInfo.environment
        for (key, value) in ["GREAT_GUI_SHELL": "/bin/zsh", "ZDOTDIR": dir.path] {
            setenv(key, value, 1)
        }
        addTeardownBlock {
            for key in ["GREAT_GUI_SHELL", "ZDOTDIR"] {
                if let original = env[key] { setenv(key, original, 1) } else { unsetenv(key) }
            }
        }
        try "PROMPT='[%?] %1~ %# '\nHISTFILE=/dev/null\n".write(
            to: dir.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
    }

    func testTerminalOpensFocusedAndKeepsItsShellAcrossNavigation() async throws {
        try useTemporaryLoginShell()
        let env = ProcessInfo.processInfo.environment
        let m = try model("")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ModernWindow().environment(m))
        window.makeKeyAndOrderFront(nil)
        defer {
            m.loginShells[.home]?.terminalSession?.terminal.terminate()
            window.close()
        }

        XCTAssertNil(m.loginShells[.home])
        m.destination = .terminal
        try await waitFor { m.loginShells[.home]?.terminalSession?.terminal.window === window }
        let session = try XCTUnwrap(m.loginShells[.home]?.terminalSession)
        let terminal = session.terminal
        func shows(_ text: String) -> Bool { String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains(text) }
        try await waitFor { window.firstResponder === terminal }
        terminal.send(txt: "cd \"$ZDOTDIR\" && [[ -o login && -o interactive && -t 0 && -t 1 ]] && printf 'interactive %s\\n' ready && read -r reply\n")
        try await waitFor { shows("interactive ready") }
        m.destination = .history
        try await waitFor { terminal.window == nil }
        // Let the initial launch's delayed keyboard focus requests expire before returning.
        try await Task.sleep(for: .milliseconds(450))
        m.destination = .terminal
        try await waitFor { terminal.window === window && window.firstResponder === terminal }
        XCTAssertTrue(m.loginShells[.home]?.terminalSession === session)
        terminal.send(txt: "pine\n")
        terminal.send(txt: "[[ $PWD = $ZDOTDIR ]] && printf 'reply=%s\\n' \"$reply\"\n")
        try await waitFor { shows("reply=pine") }
        XCTAssertTrue(shows("interactive ready"))
        XCTAssertTrue(m.scratch.steps.isEmpty)
        XCTAssertTrue(m.history.isEmpty)
        terminal.send(txt: "printf 'job %s\\n' started; /bin/sleep 60\n")
        try await waitFor { shows("job started") }
        terminal.send(txt: "\u{03}")
        try await waitFor { shows("[130]") }
        terminal.send(txt: "printf 'shell %s\\n' ready\n")
        try await waitFor { shows("shell ready") }

        if env["GREAT_GUI_TERMINAL_REPLAY"] == "codex" {
            terminal.send(txt: "codex --version\n")
            try await waitFor { shows("codex-cli ") }
        }
        if env["GREAT_GUI_TERMINAL_REPLAY"] == "open" {
            let app = NSApplication.shared
            app.activate()
            while window.isVisible {
                while let event = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                app.updateWindows()
                try await Task.sleep(for: .milliseconds(30))
            }
            return
        }
        terminal.send(txt: "exit 3\n")
        try await waitFor { m.loginShells[.home]?.isDone == true }
        guard case .done(3, _) = m.loginShells[.home]?.status else { return XCTFail("Expected shell exit 3") }
        m.startLoginShell()
        try await waitFor { m.loginShells[.home]?.terminalSession?.terminal.window === window }
        XCTAssertFalse(m.loginShells[.home]?.terminalSession === session)
    }

    func testRepositoryTerminalStartsInTheSelectedCheckout() async throws {
        try useTemporaryLoginShell()
        let m = try model("")
        let library = m.repositories
        let env = ProcessInfo.processInfo.environment
        let liveName = env["GREAT_GUI_LIVE_TERMINAL_REPO"]
        if let liveName {
            library.selected = liveName
            await library.refresh()
            XCTAssertEqual(library.entry?.name, liveName, library.error ?? "")
        } else {
            let names = ["notes", "tools", "unavailable"]
            let entries: [RepositoryLibrary.Entry] = names.enumerated().map { index, name in
                let folder = dir.appendingPathComponent("local \(index) '$(example)'", isDirectory: true)
                if name != "unavailable" {
                    let result = UpdateCheck.git(["init", "-q", folder.path], in: dir, timeout: 5)
                    XCTAssertEqual(result.status, 0)
                }
                return .init(name: name, path: "team/" + name, folder: name == "unavailable" ? nil : folder.path)
            }
            library.catalog = .init(workspace: dir.path, entries: entries)
            library.selected = names[0]
        }
        let entry = try XCTUnwrap(library.entry)
        let folder = try XCTUnwrap(entry.folder)
        let key = AppModel.ShellLocation.checkout(folder)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RepositoryScreen().environment(m))
        window.title = "Repository Terminal"
        window.makeKeyAndOrderFront(nil)
        defer {
            for shell in m.loginShells.values { shell.terminalSession?.terminal.terminate() }
            window.close()
        }
        XCTAssertTrue(m.loginShells.isEmpty)
        library.section = .terminal
        try await waitFor { m.loginShells[key]?.terminalSession?.terminal.window === window }
        let terminal = try XCTUnwrap(m.loginShells[key]?.terminalSession?.terminal)
        try await waitFor { window.firstResponder === terminal }
        terminal.send(txt: "pwd -P > \"$ZDOTDIR/cwd\"\n")
        let cwd = dir.appendingPathComponent("cwd")
        func checkWorkingDirectory(_ output: URL, matches folder: String) async throws {
            try await waitFor { (try? String(contentsOf: output, encoding: .utf8).isEmpty) == false }
            let actual = try String(contentsOf: output, encoding: .utf8).trimmingCharacters(in: .newlines)
            XCTAssertEqual(URL(fileURLWithPath: actual).resolvingSymlinksInPath().path,
                           URL(fileURLWithPath: folder).resolvingSymlinksInPath().path)
        }
        try await checkWorkingDirectory(cwd, matches: folder)
        if liveName != nil {
            terminal.send(txt: "codex --version\n")
            try await waitFor { String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("codex-cli ") }
        } else {
            terminal.send(txt: "export TAB_MARKER=first\n")
            library.selected = "tools"
            let secondFolder = try XCTUnwrap(library.entry?.folder)
            let secondKey = AppModel.ShellLocation.checkout(secondFolder)
            try await waitFor { m.loginShells[secondKey]?.terminalSession?.terminal.window === window }
            let second = try XCTUnwrap(m.loginShells[secondKey]?.terminalSession?.terminal)
            XCTAssertFalse(second === terminal)
            second.send(txt: "pwd -P > \"$ZDOTDIR/second-cwd\"\n")
            try await checkWorkingDirectory(dir.appendingPathComponent("second-cwd"), matches: secondFolder)
            library.selected = "unavailable"
            try await waitFor { second.window == nil }
            XCTAssertEqual(m.loginShells.count, 2)
            // A folder that disappears between a catalog refresh and opening its tab must fail closed.
            let moved = AppModel.ShellLocation.checkout(dir.appendingPathComponent("moved").path)
            m.startLoginShell(at: moved)
            guard case .failed = m.loginShells[moved]?.status else { return XCTFail("Opened a missing checkout") }
            XCTAssertNil(m.loginShells[moved]?.terminalSession)
            library.selected = entry.name
            try await waitFor { terminal.window === window && window.firstResponder === terminal }
            terminal.send(txt: "printf 'session=%s\\n' \"$TAB_MARKER\"\n")
            try await waitFor { String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("session=first") }
            XCTAssertNil(m.loginShells[.home])
        }
        if env["GREAT_GUI_REPOSITORY_TERMINAL_REPLAY"] == "open" {
            let app = NSApplication.shared
            app.activate()
            while window.isVisible {
                while let event = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                app.updateWindows()
                try await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    func testLiveCodexHelperReplay() async throws {
        guard let replay = ProcessInfo.processInfo.environment["GREAT_GUI_HELPER_REPLAY"] else {
            throw XCTSkip("Run scripts/codex-helper-demo.command to open the installed Codex CLI.")
        }
        let m = try model("")
        let app = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Codex Helper demo · Temporary registry"
        window.contentView = NSHostingView(rootView: TerminalScreen().environment(m))
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer {
            m.loginShells[.home]?.terminalSession?.terminal.terminate()
            window.close()
        }
        m.scratch.openHelper(in: dir.appendingPathComponent("Helper"))

        func terminal(in view: NSView) -> LocalProcessTerminalView? {
            if let terminal = view as? LocalProcessTerminalView { return terminal }
            return view.subviews.lazy.compactMap { terminal(in: $0) }.first
        }
        try await waitFor {
            guard let sheet = window.sheets.first?.contentView, let terminal = terminal(in: sheet),
                  terminal.process.running else { return false }
            let text = String(decoding: terminal.getBufferAsData(), as: UTF8.self).lowercased()
            return text.contains("codex") || text.contains("trust this")
        }
        if replay == "check" { return }
        app.activate()
        while window.isVisible && m.scratch.helper != nil {
            while let event = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                app.sendEvent(event)
            }
            app.updateWindows()
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    func testScratchStepsCanBeSelectedSavedAndReplayed() async throws {
        let m = try model("")
        m.destination = .recordCommands
        let scratch = m.scratch
        let run = AppModel.RunState(id: scratch.id, name: "scratch", run: scratch.shellLoop,
                                    cwd: scratch.directory, interactive: true)
        let pane = TerminalPane(run: run, theme: .dark, mode: .capture(scratch)) { _ in }
        let coordinator = pane.makeCoordinator()
        let terminal = pane.makeTerminal(coordinator: coordinator)
        let frame = NSRect(x: 0, y: 0, width: 680, height: 310)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = terminal
        terminal.frame = frame
        defer {
            terminal.terminate()
            withExtendedLifetime((window, coordinator)) {}
        }
        try await waitFor { scratch.phase == .ready }

        let cd = "cd /tmp"
        let verify = "pwd -P"
        let prompt = "read -r scratch_reply; printf '%s\\n' \"$scratch_reply\""
        for command in [cd, verify] {
            scratch.input = command
            scratch.submit()
            try await waitFor { scratch.phase == .ready }
        }
        scratch.input = prompt
        scratch.submit()
        terminal.send(txt: "ephemeral-input\n")
        try await waitFor { scratch.phase == .ready }
        let output = String(decoding: terminal.getBufferAsData(), as: UTF8.self)
        XCTAssertTrue(output.contains("/private/tmp"))
        XCTAssertTrue(output.contains("ephemeral-input"))
        XCTAssertEqual(scratch.steps.map(\.command), [cd, verify, prompt])
        XCTAssertTrue(m.history.isEmpty)
        scratch.include(try XCTUnwrap(scratch.steps.last).id, false)

        m.saveScratchAsCommand()
        XCTAssertEqual(m.draft.run, cd + "\n" + verify)
        XCTAssertEqual(m.draft.cwd, scratch.directory)
        m.closeNewCommand()
        XCTAssertEqual(try String(contentsOf: m.registryURL, encoding: .utf8), "")

        m.saveScratchAsCommand()
        m.draft.name = "scratch-replay"
        m.saveDraft()
        let saved = try XCTUnwrap(m.registry?.command(named: "scratch-replay"))
        XCTAssertEqual(saved.run, cd + "\n" + verify)
        XCTAssertFalse(saved.interactive)
        m.runSelected()
        try await waitFor { m.run?.isDone == true }
        XCTAssertEqual(m.run?.lines, ["/private/tmp"])
        XCTAssertFalse(try String(contentsOf: m.registryURL, encoding: .utf8).contains("ephemeral-input"))
    }

    func testGuidedTerminalPreviewsEditsAndOnlyCreatesAfterConfirmation() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["GREAT_GUI_TEST_PROJECT_GUIDE"] == "1" else {
            throw XCTSkip("Set GREAT_GUI_TEST_PROJECT_GUIDE=1 to drive the installed ds-next terminal.")
        }
        let editTemplate = environment["GREAT_GUI_TEST_SCAFFOLD_EDITS"] == "1"
        if editTemplate {
            let path = try XCTUnwrap(environment["DS_CANON"], "Set DS_CANON to a disposable canon clone.")
            guard path.hasPrefix("/"),
                  FileManager.default.fileExists(atPath: path + "/.great-gui-edit-test"),
                  FileManager.default.fileExists(atPath: path + "/index.json") else {
                XCTFail("Reusable template tests require an absolute DS_CANON with a .great-gui-edit-test sentinel and index.json.")
                return
            }
        }
        let m = try model("")
        let guide = m.projectGuide
        guide.start(in: dir)
        m.destination = .newProject
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: ModernWindow().environment(m))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        let term = try XCTUnwrap(guide.session?.terminal)
        defer { if !guide.ended { term.terminate() } }
        func until(_ label: String, _ condition: () -> Bool) async throws {
            do { try await waitFor(condition) }
            catch {
                XCTFail("Waiting for \(label): \(String(decoding: term.getBufferAsData(), as: UTF8.self))")
                throw error
            }
        }
        func see(_ text: String) async throws {
            try await until(text) { String(decoding: term.getBufferAsData(), as: UTF8.self).contains(text) }
        }
        try await see("Choose a project scaffold")
        term.send(txt: "\r")
        try await see("Project details")
        term.send(txt: "\tguide-fixture\tInspect guided creation.\t\u{01}\u{0b}Fixture Team\r")
        try await see("Review project")
        try await until("rendered files") { !guide.files.isEmpty }
        let project = dir.appendingPathComponent("guide-fixture")
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.path))
        term.send(txt: "1")
        try await see("Preview a file")
        term.send(txt: "\r")
        try await until("file selection") { guide.selectedPath == guide.files.first?.path }
        try await see("Review project")
        term.send(txt: "2")
        try await until("edit mode") { guide.files.isEmpty }
        try await see("Project details")
        term.send(txt: "\t\t\u{05} Edited.\r")
        try await until("revised preview") { guide.files.contains { $0.path == "README.md" && $0.content.contains("Edited.") } }
        try await see("Review project")
        let editor = ScaffoldEditor()
        func add(_ scope: ScaffoldEditScope, _ path: String, _ content: String) async throws {
            editor.addFile(source: guide)
            let draft = try XCTUnwrap(editor.draft)
            draft.scope = scope
            draft.newPath = path
            draft.text = content
            await editor.save()
            XCTAssertNil(editor.draft, draft.error ?? "Add File should close after adding the file.")
        }
        func remove(_ scope: ScaffoldEditScope, _ file: ScaffoldPreview.File) async throws {
            guide.selectedPath = file.path
            editor.removeFile(file, source: guide)
            let draft = try XCTUnwrap(editor.draft)
            draft.scope = scope
            await editor.save()
            XCTAssertNil(editor.draft, draft.error ?? "Remove File should close after removing the file.")
            XCTAssertFalse(guide.files.contains { $0.path == file.path })
            XCTAssertNotEqual(guide.selectedPath, file.path)
        }
        func move(_ scope: ScaffoldEditScope, _ file: ScaffoldPreview.File, to path: String) async throws {
            editor.moveFile(file, source: guide)
            let draft = try XCTUnwrap(editor.draft)
            draft.scope = scope
            draft.newPath = path
            await editor.save()
            XCTAssertNil(editor.draft, draft.error ?? "Move File should close after moving the file.")
        }
        let sharedPath = "examples/starter.md"
        let movedSource = "guides/__package__/welcome.md"
        let projectWelcome = "project-notes/welcome.md"
        var sharedRemoval: ScaffoldPreview.File?
        if editTemplate {
            let before = try XCTUnwrap(guide.editRequest)
            let file = try XCTUnwrap(guide.files.first { $0.path == ".gitignore" })
            editor.open(.template, file: file, source: guide)
            let draft = try XCTUnwrap(editor.draft)
            draft.text += "\n# Shared starter for {{name}}\n"
            await editor.save()
            XCTAssertNil(editor.draft, draft.error ?? "The template editor should close after a save.")
            let updated = try XCTUnwrap(guide.editRequest)
            XCTAssertEqual(updated.scaffold.version, before.scaffold.version + 1)
            XCTAssertNotEqual(updated.scaffold.hash, before.scaffold.hash)
            XCTAssertEqual(updated.answers, before.answers)
            let refreshed = try XCTUnwrap(guide.files.first { $0.path == file.path })
            XCTAssertTrue(refreshed.content.contains("# Shared starter for guide-fixture"))
            XCTAssertEqual(refreshed.template?.content, draft.text)
            try await add(.template, sharedPath, "Welcome to {{name}}.\n")
            XCTAssertEqual(guide.selectedPath, sharedPath)
            let starter = try XCTUnwrap(guide.files.first { $0.path == sharedPath })
            XCTAssertEqual(starter.content, "Welcome to guide-fixture.\n")
            editor.open(.project, file: starter, source: guide)
            let projectDraft = try XCTUnwrap(editor.draft)
            projectDraft.text += "Notes for this project.\n"
            await editor.save()
            let customized = try XCTUnwrap(guide.files.first { $0.path == sharedPath })
            try await move(.project, customized, to: projectWelcome)
            let renamed = try XCTUnwrap(guide.files.first { $0.path == projectWelcome })
            XCTAssertEqual(guide.selectedPath, projectWelcome)
            try await move(.template, renamed, to: movedSource)
            XCTAssertEqual(guide.selectedPath, projectWelcome)
            let moved = try XCTUnwrap(guide.files.first { $0.path == projectWelcome })
            XCTAssertEqual(moved.content, projectDraft.text)
            XCTAssertEqual(moved.template?.path, movedSource)
            XCTAssertNil(guide.editConflict)
            XCTAssertFalse(guide.files.contains { $0.path == sharedPath || $0.path == "guides/guide_fixture/welcome.md" })
            let removed = try XCTUnwrap(guide.files.first { $0.path.hasPrefix("src/") && $0.removable == true && $0.template != nil })
            sharedRemoval = removed
            try await remove(.template, removed)
        }
        let file = try XCTUnwrap(guide.files.first { $0.path == ".gitignore" })
        editor.open(.project, file: file, source: guide)
        let draft = try XCTUnwrap(editor.draft)
        draft.text += "\n# Only this project\n"
        let expected = draft.text
        await editor.save()
        XCTAssertNil(editor.draft, draft.error ?? "The project editor should close after applying the change.")
        let edited = try XCTUnwrap(guide.files.first { $0.path == file.path })
        XCTAssertEqual(edited.content, expected)
        XCTAssertTrue(edited.isEdited)
        XCTAssertEqual(edited.template?.content, file.template?.content)
        let projectPath = "00-notes/project-only.md"
        let removed = try XCTUnwrap(guide.files.first { $0.path.hasPrefix("tests/") && $0.removable == true })
        try await remove(.project, removed)
        term.send(txt: "1")
        try await see("Preview a file")
        try await add(.project, projectPath, "Only guide-fixture.\n")
        XCTAssertEqual(guide.selectedPath, projectPath)
        guide.selectedPath = file.path
        // The keyboard picker was already open when the native editor added this path.
        try await see(projectPath)
        term.send(txt: projectPath + "\r")
        try await until("new file selected from the keyboard") { guide.selectedPath == projectPath }
        try await see("Review project")
        let movedPath = "00-notes/moved-project.md"
        term.send(txt: "1")
        try await see("Preview a file")
        try await move(.project, try XCTUnwrap(guide.files.first { $0.path == projectPath }), to: movedPath)
        XCTAssertEqual(guide.selectedPath, movedPath)
        XCTAssertFalse(guide.files.contains { $0.path == projectPath })
        guide.selectedPath = file.path
        try await see(movedPath)
        term.send(txt: movedPath + "\r")
        try await until("moved file selected from the keyboard") { guide.selectedPath == movedPath }
        try await see("Review project")
        if editTemplate {
            let current = try XCTUnwrap(guide.editRequest)
            var answers = current.answers
            answers["name"] = "second-project"
            let fresh = ScaffoldPreview.Request(scaffold: current.scaffold, answers: answers)
            let next: ScaffoldPreview.Result = try ScaffoldCommand.read(.preview, body: JSONEncoder().encode(fresh))
            let nextFile = try XCTUnwrap(next.files.first { $0.path == file.path })
            XCTAssertTrue(nextFile.content.contains("# Shared starter for second-project"))
            XCTAssertFalse(nextFile.content.contains("# Only this project"))
            let nextWelcome = try XCTUnwrap(next.files.first { $0.path == "guides/second_project/welcome.md" })
            XCTAssertEqual(nextWelcome.content, "Welcome to second-project.\n")
            XCTAssertEqual(nextWelcome.template?.content, "Welcome to {{name}}.\n")
            XCTAssertFalse(next.files.contains { $0.path == sharedPath || $0.path == projectWelcome })
            let removedSource = try XCTUnwrap(sharedRemoval?.template?.path)
            XCTAssertFalse(next.files.contains { $0.template?.path == removedSource })
            XCTAssertFalse(next.files.contains { $0.path == projectPath || $0.path == movedPath })
            XCTAssertTrue(next.files.contains { $0.path == removed.path })
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.path))
        term.send(txt: "3")
        try await see("Parent folder")
        term.send(txt: "\u{1b}")
        try await see("Review project")
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.path))
        term.send(txt: "3")
        try await see("Parent folder")
        term.send(txt: "\r")
        try await until("completion") { guide.ended }
        XCTAssertFalse(guide.failed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: project.appendingPathComponent(".git/HEAD").path))
        for file in guide.files {
            XCTAssertEqual(try Data(contentsOf: project.appendingPathComponent(file.path)), Data(file.content.utf8))
        }
        let committed = UpdateCheck.git(["show", "HEAD:.gitignore"], in: project, timeout: 5)
        XCTAssertEqual(committed.status, 0)
        XCTAssertEqual(committed.output, expected)
        let tree = UpdateCheck.git(["ls-tree", "-r", "--name-only", "HEAD"], in: project, timeout: 5)
        XCTAssertEqual(tree.status, 0)
        XCTAssertEqual(Set(tree.output.split(separator: "\n").map(String.init)), Set(guide.files.map(\.path)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.appendingPathComponent(projectPath).path))
        XCTAssertEqual(UpdateCheck.git(["show", "HEAD:" + movedPath], in: project, timeout: 5).output, "Only guide-fixture.\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.appendingPathComponent(removed.path).path))
        if let sharedRemoval {
            XCTAssertFalse(FileManager.default.fileExists(atPath: project.appendingPathComponent(sharedRemoval.path).path))
        }
        let count = UpdateCheck.git(["rev-list", "--count", "HEAD"], in: project, timeout: 5)
        XCTAssertEqual(count.output.trimmingCharacters(in: .whitespacesAndNewlines), "1")
    }

    private func waitFor(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for the shell", file: file, line: line)
        throw NSError(domain: "ScratchSessionTest", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for the shell"])
    }

    // MARK: a copy of a team command (DECISIONS local-037)

    func testACopyOfATeamCommandDoesNotCarryItsSchedule() throws {
        let m = try model("", team: """
        [[command]]
        name = "nightly"
        run = "echo nightly"
        schedule = "daily 03:00"
        """)
        let team = try XCTUnwrap(m.registry?.command(named: "nightly"))
        XCTAssertEqual(team.origin, .team)
        XCTAssertNil(team.schedule, "a team schedule is held back on load")
        m.openEditCommand(team)
        XCTAssertEqual(m.copyOf, "nightly")
        XCTAssertNil(m.editingName, "a team command is copied, not edited")
        XCTAssertEqual(m.draft.schedule, "", "the copy's schedule starts empty: saving must not arm anything")
        XCTAssertEqual(m.suggestedSchedule?.text, "daily 03:00", "the team's schedule is offered, as a switch")
        m.saveDraft()
        let mine = try XCTUnwrap(m.registry?.command(named: "nightly"))
        XCTAssertEqual(mine.origin, .personal)
        XCTAssertNil(mine.schedule)
        XCTAssertNil(m.copyOf)
        XCTAssertNil(m.suggestedSchedule)
    }

    func testEditingYourOwnScheduledCommandKeepsItsSchedule() throws {
        let m = try model("""
        [[command]]
        name = "mine"
        run = "echo mine"
        schedule = "weekdays 08:30"
        """)
        m.openEditCommand(try XCTUnwrap(m.registry?.command(named: "mine")))
        XCTAssertEqual(m.editingName, "mine")
        XCTAssertEqual(m.draft.schedule, "weekdays 08:30")
        XCTAssertNil(m.suggestedSchedule)
    }

    // MARK: the scheduler a snapshot or a test gets

    func testASnapshotModelCannotReachTheRealAgents() throws {
        let real = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents").path
        for screen in try Snapshot.screens() {
            let s = screen.model.scheduler
            XCTAssertNotEqual(s.agentsDir.path, real, "\(screen.name): drawing a screen must never sync the real agents")
            XCTAssertFalse(s.label(for: "x").hasPrefix("com.cwkoenigs.the-great-gui.cmd."), "\(screen.name): not the real label prefix")
        }
    }

    // MARK: staged rows, and what a file's state allows

    func testAStagedModelNeverAsksTheKeychain() throws {
        let m = try model("")
        let rows = [AppModel.SecretRow(name: "made-up", inKeychain: true, usedBy: [])]
        m.stage(secretRows: rows)
        m.refreshSecrets()
        XCTAssertEqual(m.secretRows, rows)
    }

    func testWhatEachFileStateAllows() {
        XCTAssertEqual(AppModel.fileActions(for: .inSync), [])
        XCTAssertEqual(AppModel.fileActions(for: .notStored), [.store])
        XCTAssertEqual(AppModel.fileActions(for: .notOnDisk), [.restore])
        XCTAssertEqual(AppModel.fileActions(for: .differs), [.store, .restore])
        XCTAssertEqual(AppModel.fileActions(for: .wrongMode), [.fixMode])
        XCTAssertEqual(AppModel.fileActions(for: .missing), [])
        XCTAssertEqual(AppModel.fileActions(for: nil), [])
    }

    func testAnAbsentFileCanStillBeAddedAndAFolderCannot() {
        XCTAssertTrue(AppModel.PathCheck.Kind.found.canAdd)
        XCTAssertTrue(AppModel.PathCheck.Kind.absent.canAdd)
        for kind in [AppModel.PathCheck.Kind.empty, .folder, .tooBig, .relative] { XCTAssertFalse(kind.canAdd) }
    }

    // MARK: the list

    func testArrowKeysMoveWithinWhatIsShown() throws {
        let m = try model("""
        [[command]]
        name = "a"
        run = "echo a"
        group = "one"

        [[command]]
        name = "b"
        run = "echo b"
        group = "two"

        [[command]]
        name = "c"
        run = "echo c"
        group = "one"
        """)
        XCTAssertEqual(m.selected, "a")
        m.moveSelection(1)
        XCTAssertEqual(m.selected, "b")
        m.moveSelection(5)
        XCTAssertEqual(m.selected, "c", "it stops at the last row")
        m.destination = .group("one")
        m.clampSelection()
        m.moveSelection(-1)
        XCTAssertEqual(m.selected, "a", "within a group it skips the others")
    }

    // MARK: a run that needs no secret starts at once

    func testARunWithNoSecretIsRunningAsSoonAsItStarts() throws {
        let m = try model("""
        [[command]]
        name = "plain"
        run = "true"
        env = { PAGER = "cat" }
        """)
        m.start(try XCTUnwrap(m.registry?.command(named: "plain")), params: [:])
        XCTAssertEqual(m.run?.status, .running, "no Keychain read, so no waiting state")
        XCTAssertEqual(m.run?.env["PAGER"], "cat")
        m.terminate()
    }

    // MARK: --capture (DECISIONS local-038)

    func testCaptureKeepsTheNewestBytesAndStartsAtALine() {
        let c = CLI.Capture()
        c.append("first line\n")
        XCTAssertEqual(c.text, "first line\n")
        XCTAssertFalse(c.truncated)
        let line = String(repeating: "x", count: 99) + "\n"
        for _ in 0..<1000 { c.append(line) }          // 100,000 bytes after the first line
        XCTAssertTrue(c.truncated)
        XCTAssertLessThanOrEqual(c.text.utf8.count, CLI.Capture.limit)
        XCTAssertFalse(c.text.contains("first line"), "the front is what goes")
        XCTAssertTrue(c.text.hasPrefix("x"), "it starts at the beginning of a kept line")
        XCTAssertTrue(c.text.hasSuffix(line))
        XCTAssertEqual(c.text.split(separator: "\n").map(\.count).min(), 99, "no partial line survives the cut")
        XCTAssertEqual(c.fields["output_truncated"] as? Bool, true)
    }

    // MARK: the version a build reports

    func testOutsideABundleTheVersionIsBare() {
        XCTAssertNil(Version.commit)
        XCTAssertEqual(Version.full, Version.string)
    }
}
