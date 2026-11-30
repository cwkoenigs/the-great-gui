import Foundation
import Observation

@MainActor @Observable
final class RecentQuestions {
    struct Documentation: Codable, Equatable, Sendable {
        let path: String
        let reason: String
    }

    struct Review: Decodable, Sendable {
        let question: String
        let summary: String
        let suggestion: String
        var replaces: String?
        var documentation: Documentation?
        var documentationReviewed: Bool?
    }

    struct Entry: Codable, Identifiable {
        let id: String
        let question: String
        let summary: String
        let sources: [DocsChat.Source]
        let provider: DocsChat.Provider
        let updated: Date
        var suggestion: String
        var dismissed: String?
        var documentation: Documentation?
        var documentationReviewed: Bool?
        var dismissedDocumentation: Bool?
        var savedFile: String?
    }

    struct Context: Encodable {
        let id: String
        let question: String
        let path: String
    }

    private let preferences: UserDefaults
    private let prefix: String
    private(set) var entries: [Entry] = []

    init(preferences: UserDefaults, library: String) {
        self.preferences = preferences
        prefix = "recentDocsQuestion:\(library):"
        reload()
    }

    private func reload() {
        entries = preferences.dictionaryRepresentation().compactMap { key, value in
            guard key.hasPrefix(prefix), let data = value as? Data else { return nil }
            return try? JSONDecoder().decode(Entry.self, from: data)
        }.sorted { $0.updated > $1.updated }
    }

    func context(for provider: DocsChat.Provider) -> [Context] {
        entries.filter { $0.provider == provider }.prefix(12).compactMap { entry in
            entry.sources.first.map { Context(id: entry.id, question: entry.question, path: $0.path) }
        }
    }

    func save(_ review: Review, sources: [DocsChat.Source], provider: DocsChat.Provider) throws {
        guard !sources.isEmpty else { return }
        reload()
        let old = entries.first { entry in
            entry.provider == provider && (entry.id == review.replaces ||
                (entry.question.caseInsensitiveCompare(review.question) == .orderedSame &&
                 entry.sources.first?.path == sources.first?.path))
        }
        let entry = Entry(id: old?.id ?? UUID().uuidString, question: review.question, summary: review.summary,
                          sources: sources, provider: provider, updated: Date(), suggestion: review.suggestion,
                          dismissed: old?.dismissed, documentation: review.documentation,
                          documentationReviewed: review.documentationReviewed,
                          dismissedDocumentation: old?.summary == review.summary && old?.documentation == review.documentation
                            ? old?.dismissedDocumentation : nil,
                          savedFile: old?.savedFile)
        try write(entry)
    }

    func dismiss(_ entry: Entry) throws {
        var updated = entry
        updated.dismissed = entry.suggestion
        try write(updated)
    }

    private func write(_ entry: Entry) throws {
        preferences.set(try JSONEncoder().encode(entry), forKey: prefix + entry.id)
        reload()
    }

    func finishDocumentation(_ id: String, file: String? = nil) throws {
        reload()
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        entry.documentationReviewed = true
        entry.dismissedDocumentation = true
        if let file { entry.savedFile = file }
        try write(entry)
    }
}
