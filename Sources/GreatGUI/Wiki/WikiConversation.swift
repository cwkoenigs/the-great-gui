import Foundation
import Observation

/// The Wiki owns these sessions so hiding the pane or visiting another screen keeps the conversation.
@MainActor @Observable
final class WikiConversation {
    enum Provider: Hashable, Identifiable {
        case apple, cli(DocsChat.Provider)
        var id: Self { self }
        var title: String {
            switch self {
            case .apple: "Apple on-device"
            case .cli(let cli): cli.title
            }
        }
    }

    struct Turn: Identifiable {
        let id = UUID()
        let question: String
        let page: String?
        let reply: String
    }

    var visible = false
    var provider = Provider.apple
    private(set) var terminals: [DocsChat.Provider: AppModel.RunState] = [:]
    var draft = ""
    private(set) var pending: String?
    private(set) var turns: [Turn] = []
    private(set) var error = ""

    func start(_ cli: DocsChat.Provider, vault: WikiVault, environment: [String: String]) {
        guard terminals[cli]?.status != .running else { return }
        var run = AppModel.RunState(name: cli.title, run: cli.rawValue, cwd: vault.root.path,
                                    interactive: true, env: environment)
        run.env["GREAT_GUI_WIKI_ROOT"] = vault.root.path
        do {
            try vault.prepareAgentDirectory()
        } catch {
            run.status = .failed(what: "Could not open the wiki folder.", fix: error.localizedDescription)
            terminals[cli] = run
            return
        }
        let id = run.id
        run.terminalSession = CommandTerminalSession(run: run, mode: .wikiCLI(cli, root: vault.root)) { [weak self] code in
            guard let self, let current = terminals[cli], current.id == id else { return }
            switch code {
            case 0: terminals[cli]?.status = .done(code: 0, seconds: Date().timeIntervalSince(current.startedAt))
            case 127: terminals[cli]?.status = .failed(what: "\(cli.title) CLI was not found.", fix: "Install it on your login shell’s PATH, then start again.")
            default: terminals[cli]?.status = .failed(what: "\(cli.title) stopped.", fix: "Check the terminal output and start again.")
            }
        }
        terminals[cli] = run
    }

    func send(state: WikiSnapshot, page: WikiPage?) async {
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pending == nil, !input.isEmpty else { return }
        guard input.count <= 1000 else { error = "Keep each message within 1,000 characters."; return }
        pending = input
        error = ""
        draft = ""
        defer { pending = nil }
        do {
            let reply = try await WikiAssistant.converse(input, page: page, history: turns, state: state)
            turns.append(Turn(question: input, page: page?.title, reply: reply))
        } catch {
            self.error = error.localizedDescription
            draft = input
        }
    }

    func newChat() {
        guard pending == nil else { return }
        turns = []
        draft = ""
        error = ""
    }
}
