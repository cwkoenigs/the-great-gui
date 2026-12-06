import Foundation
import Observation
import Runner

@MainActor @Observable
final class DocsChat {
    enum Provider: String, CaseIterable, Identifiable, Codable, Sendable {
        case codex, cortex
        var id: Self { self }
        var title: String { self == .codex ? "Codex" : "Cortex" }
    }

    struct Source: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let path: String
        var fragment: String?
        var file: String?
        var line: Int?
    }

    struct CodeTarget: Codable, Equatable, Sendable {
        let repo: String
        let path: String
        let name: String
        var definitionLine: Int?
    }

    struct Message: Identifiable, Sendable {
        let id = UUID()
        let provider: Provider
        let role: String
        let text: String
        var sources: [Source] = []
        var codeTarget: CodeTarget?
        var saved = false
    }

    struct Reply: Decodable, Sendable {
        var answer: String?
        var sources: [Source]?
        var error: String?
        var learning: RecentQuestions.Review?
        var learningError: String?
        var codeTarget: CodeTarget?
    }

    private struct Request: Encodable {
        struct Turn: Encodable {
            let role: String
            let text: String
        }
        let question: String
        let history: [Turn]
        var previousFunction: CodeTarget?
        let repositoryFolders: [String: [String: String]]
        let currentSource: String?
        let learn: Bool
        let recent: [RecentQuestions.Context]
    }

    var provider: Provider = .codex
    var draft = ""
    private(set) var messages: [Message] = []
    private(set) var asking = false
    private(set) var note: AppModel.Note?

    private let run: @Sendable (Provider, Data) throws -> Reply
    private let recentQuestions: RecentQuestions?
    private let preferences: UserDefaults

    init(recentQuestions: RecentQuestions? = nil,
         preferences: UserDefaults = .standard,
         run: @escaping @Sendable (Provider, Data) throws -> Reply = { try DocsChat.request($0, $1) }) {
        self.recentQuestions = recentQuestions
        self.preferences = preferences
        self.run = run
    }

    func submit(currentSource: String? = nil) {
        let question = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        guard !asking, !question.isEmpty else { return }
        let picked = provider
        let conversation = messages.filter { $0.provider == picked }.suffix(6)
        let history = conversation.map {
            Request.Turn(role: $0.role, text: String($0.text.prefix(3000)))
        }
        let request = Request(question: question, history: history, previousFunction: conversation.last?.codeTarget,
                              repositoryFolders: DocsBuild.folderMaps(in: preferences),
                              currentSource: currentSource,
                              learn: recentQuestions != nil, recent: recentQuestions?.context(for: picked) ?? [])
        asking = true
        note = nil
        draft = ""
        messages.append(.init(provider: picked, role: "user", text: question))
        let invoke = run
        Task {
            defer { asking = false }
            do {
                let data = try JSONEncoder().encode(request)
                let result = try await Task.detached(priority: .userInitiated) { try invoke(picked, data) }.value
                guard let answer = result.answer, !answer.isEmpty else {
                    throw DocsBuild.Failure(message: result.error ?? "The provider returned no answer.")
                }
                messages.append(.init(provider: picked, role: "assistant", text: answer,
                                      sources: result.sources ?? [], codeTarget: result.codeTarget))
                if let review = result.learning {
                    do {
                        try recentQuestions?.save(review, sources: result.sources ?? [], provider: picked)
                        messages[messages.count - 1].saved = recentQuestions != nil && result.sources?.isEmpty == false
                    } catch {
                        note = .init(ok: false, text: "Could not save the question", fix: error.localizedDescription)
                    }
                } else if let error = result.learningError {
                    note = .init(ok: false, text: "Recently Asked", fix: error)
                }
            } catch {
                messages.removeLast()
                note = .init(ok: false, text: "\(picked.title) could not answer", fix: error.localizedDescription)
                draft = question
            }
        }
    }

    func reset() {
        guard !asking else { return }
        messages.removeAll()
        draft = ""
        note = nil
    }

    func reportError(_ message: String, title: String = "Recently Asked") {
        note = .init(ok: false, text: title, fix: message)
    }

    func reassessDocumentation(_ entry: RecentQuestions.Entry) async throws {
        guard let recentQuestions else { return }
        let request = Request(question: entry.question, history: [], repositoryFolders: DocsBuild.folderMaps(in: preferences),
                              currentSource: entry.sources.first?.path,
                              learn: true, recent: recentQuestions.context(for: entry.provider))
        let data = try JSONEncoder().encode(request)
        let invoke = run
        let reply = try await Task.detached { try invoke(entry.provider, data) }.value
        if let error = reply.error ?? reply.learningError { throw DocsBuild.Failure(message: error) }
        guard var review = reply.learning else {
            try recentQuestions.finishDocumentation(entry.id)
            return
        }
        guard review.documentationReviewed == true else {
            throw DocsBuild.Failure(message: "Update ds-next to review documentation proposals.")
        }
        review.replaces = entry.id
        try recentQuestions.save(review, sources: reply.sources ?? [], provider: entry.provider)
    }

    nonisolated static func request(_ provider: Provider, _ body: Data, index: URL? = nil, workspace: ProjectWorkspace = .init()) throws -> Reply {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ProcessRun.defaultShell())
        process.arguments = ["-lc", InternalApps.installed().loginCommand("exec ds-next ask-docs --provider " + provider.rawValue)]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment = workspace.environment().filter { !$0.key.hasPrefix("GREAT_GUI_") }
        if let index {
            guard FileManager.default.isReadableFile(atPath: index.path) else {
                throw DocsBuild.Failure(message: "The repository Docs index is unavailable. Click Refresh in Docs, then ask again.")
            }
            process.environment?["DS_DOCS_SOURCE_INDEX"] = index.path
        }
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try input.fileHandleForWriting.write(contentsOf: body)
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw DocsBuild.Failure(message: "Install a version of ds-next with the wiki workspace commands and try again.")
        }
        return reply
    }
}
