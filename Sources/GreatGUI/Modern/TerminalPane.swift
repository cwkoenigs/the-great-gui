import AppKit
import Registry
import Runner
import SwiftTerm
import SwiftUI
import TerminalDesign

/// An interactive run: SwiftTerm's local-process terminal, drawn in the design's colours, running the
/// command in an interactive login shell so aliases and PATH are yours.
struct TerminalPane: NSViewRepresentable {
    enum Mode {
        case command
        case projectGuide
        case curation(RepositoryLibrary.Action, folder: String)
        case capture(ScratchSession)
        case shell
        case helper
        case wikiCLI(DocsChat.Provider, root: URL)

        var scratch: ScratchSession? {
            if case .capture(let scratch) = self { return scratch }
            return nil
        }

        func arguments(for run: AppModel.RunState, shell: String) -> [String] {
            switch self {
            case .command: ["-lic", run.run]
            case .projectGuide: ["ds-next", "project-guide", "--gui"]
            case let .curation(action, folder): ["ds-next", "curate", action.rawValue, "--repo", folder]
            case .capture: ["-lc", run.run]
            // SwiftTerm treats chdir as best effort. env -C also checks it in the child before exec.
            case .shell: (run.cwd.map { ["-C", $0] } ?? []) + [shell, "-li"]
            case .helper: ["-lic", "exec codex --no-alt-screen"]
            case let .wikiCLI(provider, root):
                // Login startup can change directory. Check the vault again immediately before exec.
                ["-lic", "exec /usr/bin/env -C " + Registry.shellQuote(root.path) + " " + provider.rawValue]
            }
        }

        var stopsOnClose: Bool {
            if case .command = self { return false }
            return true
        }
    }

    let run: AppModel.RunState
    let theme: TermTheme
    var mode: Mode = .command
    let onExit: (Int32?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(mode: mode, onExit: onExit) }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        makeTerminal(coordinator: context.coordinator)
    }

    func makeTerminal(coordinator: Coordinator, initialSize: NSSize? = nil,
                      shell: String = ProcessRun.defaultShell()) -> LocalProcessTerminalView {
        let view = MountedTerminalView(frame: NSRect(origin: .zero, size: initialSize ?? .zero))
        view.processDelegate = coordinator
        view.font = TermFont.nsFont()
        Self.apply(theme, to: view)
        var env: [String: String]
        switch mode {
        case .capture, .shell, .helper, .wikiCLI: env = DocsBuild.toolEnvironment()
        default: env = ProcessInfo.processInfo.environment
        }
        env.merge(run.env) { _, new in new }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        let executable: String
        switch mode {
        case .projectGuide, .curation, .shell: executable = "/usr/bin/env"
        default: executable = shell
        }
        coordinator.observeGuide(in: view)
        coordinator.observeScratch(in: view)
        let args = mode.arguments(for: run, shell: shell)
        let launch: (LocalProcessTerminalView) -> Void = { [run] terminal in
            coordinator.attachScratch(to: terminal)
            terminal.startProcess(executable: executable, args: args,
                                  environment: env.map { "\($0.key)=\($0.value)" }, currentDirectory: run.cwd)
            guard coordinator.scratch == nil else { return }
            // The split view's lists may hold the keyboard a beat longer.
            for delay in [0.0, 0.15, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak terminal] in
                    guard let terminal else { return }
                    terminal.window?.makeFirstResponder(terminal)
                }
            }
        }
        if initialSize != nil { launch(view) }
        else { view.launch = launch }
        return view
    }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        Self.apply(theme, to: view)
    }

    static func dismantleNSView(_ view: LocalProcessTerminalView, coordinator: Coordinator) {
        guard coordinator.stopsOnClose else { return }
        view.terminate()
        DispatchQueue.main.async { coordinator.endScratch() }
    }

    static func apply(_ t: TermTheme, to view: LocalProcessTerminalView) {
        view.nativeBackgroundColor = NSColor(t.bg)
        view.nativeForegroundColor = NSColor(t.text)
        view.caretColor = NSColor(t.cursorBg)
        view.selectedTextBackgroundColor = NSColor(t.hl)
        view.installColors(ansi(t))
    }

    /// The 16 ANSI colours from the roles: outcomes keep their meaning, blues are the brand and accent.
    static func ansi(_ t: TermTheme) -> [SwiftTerm.Color] {
        let roles: [Tokens.Role] = [.bg, .err, .ok, .warn, .brand, .accent, .accent, .text,
                                    .dim, .err, .ok, .warn, .brand, .strong, .strong, .text]
        return roles.map { role in
            let c = TermTheme.rgb8(t.hex(role))
            return SwiftTerm.Color(red8: c.r, green8: c.g, blue8: c.b)
        }
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        let onExit: (Int32?) -> Void
        let stopsOnClose: Bool
        weak var scratch: ScratchSession?
        private let scratchID: UUID?
        private var oscObservation: TerminalOscObservation?
        var guideEvent: (@MainActor (Data) -> Void)?

        @MainActor
        func observeGuide(in view: LocalProcessTerminalView) {
            guard let guideEvent else { return }
            let prefix = Array("GreatGUIProject=".utf8)
            oscObservation = view.observeOscEvents { event in
                guard event.code == 1337, event.payload.starts(with: prefix) else { return }
                let payload = Data(event.payload.dropFirst(prefix.count))
                DispatchQueue.main.async { guideEvent(payload) }
            }
        }

        @MainActor
        init(mode: Mode, onExit: @escaping (Int32?) -> Void) {
            let scratch = mode.scratch
            self.scratch = scratch
            scratchID = scratch?.id
            stopsOnClose = mode.stopsOnClose
            self.onExit = onExit
        }

        @MainActor
        func observeScratch(in view: LocalProcessTerminalView) {
            guard let id = scratchID else { return }
            let code = ScratchSession.markerCode
            let payload = ScratchSession.markerPayload(id: id)
            oscObservation = view.observeOscEvents { [weak self] event in
                guard event.code == code, event.payload.elementsEqual(payload.utf8) else { return }
                Task { @MainActor in self?.scratch?.shellReady(id: id) }
            }
        }

        @MainActor
        func attachScratch(to view: LocalProcessTerminalView) {
            guard let id = scratchID else { return }
            scratch?.attach(id: id) { [weak view] command in
                guard let view else { return }
                view.window?.makeFirstResponder(view)
                view.send(txt: command)
            }
        }

        @MainActor
        func endScratch() {
            guard let id = scratchID else { return }
            scratch?.end(id: id)
        }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func processFailedToStart(source: TerminalView, error: LocalProcessError) {
            DispatchQueue.main.async { [weak self, onExit] in
                self?.endScratch()
                onExit(nil)
            }
        }
        func processTerminated(source: TerminalView, exitCode: Int32?) {
            // SwiftTerm drains the last output before exit. Request a frame for short runs.
            source.requestRedraw()
            DispatchQueue.main.async { [weak self, onExit] in
                self?.endScratch()
                onExit(exitCode)
            }
        }
    }
}

/// Created by Run. The PTY, scrollback and exit delegate live together until the run is replaced.
@MainActor
final class CommandTerminalSession: NSObject {
    let terminal: LocalProcessTerminalView
    private let coordinator: TerminalPane.Coordinator

    init(run: AppModel.RunState, mode: TerminalPane.Mode = .command,
         guideEvent: (@MainActor (Data) -> Void)? = nil, onExit: @escaping (Int32?) -> Void) {
        let pane = TerminalPane(run: run, theme: .dark, mode: mode, onExit: onExit)
        coordinator = pane.makeCoordinator()
        coordinator.guideEvent = guideEvent
        // A nonzero grid also preserves fast output before the first window is attached.
        let size = NSSize(width: 80 * TermFont.cellWidth, height: 24 * TermFont.line)
        terminal = pane.makeTerminal(coordinator: coordinator, initialSize: size)
    }
}

/// SwiftUI may create several presentations of the same run. Only the host that owns the
/// terminal accepts input. Another window can bring that same live terminal and its buffer here.
struct CommandTerminalPane: NSViewRepresentable {
    let session: CommandTerminalSession
    let theme: TermTheme

    func makeNSView(context: Context) -> Host { Host(frame: .zero) }

    func updateNSView(_ host: Host, context: Context) {
        host.display(session, theme: theme)
    }

    static func dismantleNSView(_ host: Host, coordinator: ()) {
        host.detach()
    }

    final class Host: NSView {
        private var session: CommandTerminalSession?
        private let showButton = NSButton(title: "Show Terminal Here", target: nil, action: nil)

        override init(frame: NSRect) {
            super.init(frame: frame)
            showButton.target = self
            showButton.action = #selector(attach)
            showButton.translatesAutoresizingMaskIntoConstraints = false
            addSubview(showButton)
            NSLayoutConstraint.activate([
                showButton.centerXAnchor.constraint(equalTo: centerXAnchor),
                showButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // SwiftUI can attach the retained terminal before its new host belongs to a window.
            DispatchQueue.main.async { [weak self] in
                guard let self, let terminal = self.session?.terminal, terminal.superview === self,
                      let window = self.window, window.attachedSheet == nil else { return }
                window.makeFirstResponder(terminal)
            }
        }

        func display(_ next: CommandTerminalSession, theme: TermTheme) {
            TerminalPane.apply(theme, to: next.terminal)
            guard session !== next else { return }
            detach()
            session = next
            if next.terminal.window == nil { attach() }
        }

        func detach() {
            if let terminal = session?.terminal, terminal.superview === self { terminal.removeFromSuperview() }
            session = nil
        }

        @objc private func attach() {
            guard let terminal = session?.terminal else { return }
            terminal.removeFromSuperview()
            terminal.frame = bounds
            terminal.autoresizingMask = [.width, .height]
            addSubview(terminal)
            terminal.requestRedraw()
            window?.makeFirstResponder(terminal)
        }

        override func willRemoveSubview(_ subview: NSView) {
            if subview === session?.terminal { showButton.isHidden = false }
            super.willRemoveSubview(subview)
        }

        override func didAddSubview(_ subview: NSView) {
            super.didAddSubview(subview)
            if subview === session?.terminal { showButton.isHidden = true }
        }
    }
}

private final class MountedTerminalView: LocalProcessTerminalView {
    var launch: ((LocalProcessTerminalView) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        launchIfReady()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        launchIfReady()
    }

    private func launchIfReady() {
        // A fast shell can finish before SwiftUI attaches and sizes the terminal.
        guard let launch, window != nil, bounds.width > 0, bounds.height > 0 else { return }
        self.launch = nil
        launch(self)
    }
}
