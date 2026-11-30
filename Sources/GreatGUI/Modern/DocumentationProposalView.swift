import SwiftUI
import TerminalDesign

private final class ProposalReview: ObservableObject {
    @Published var draft: RepositoryLibrary.FAQDraft?
    @Published var busy = false
    @Published var error: String?

    @MainActor func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await action() }
        catch {
            self.error = error.localizedDescription
            draft = nil
        }
    }
}

struct DocumentationProposalView: View {
    let entry: RecentQuestions.Entry
    let docs: DocsLibrary
    let palette: Palette
    @Environment(AppModel.self) private var model
    @StateObject private var review = ProposalReview()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let file = entry.savedFile {
                Text("Saved to " + file).font(.callout).textSelection(.enabled)
            } else if let proposal = entry.documentation, entry.dismissedDocumentation != true {
                Divider()
                Text("Suggested for repo docs").sectionLabel(palette)
                Text(proposal.reason)
                if let draft = review.draft {
                    Text(draft.folder + "/" + draft.file).font(.callout.monospaced()).textSelection(.enabled)
                    Text("Git branch " + draft.branch).font(.callout).foregroundStyle(palette.muted)
                    Text(verbatim: draft.markdown).font(.callout.monospaced()).textSelection(.enabled).codeBlock(palette)
                    HStack {
                        Button("Approve & save") {
                            Task { await review.perform {
                                let saved = try await model.repositories.faq(entry, approved: draft)
                                try docs.recentQuestions.finishDocumentation(entry.id, file: saved.folder + "/" + saved.file)
                                docs.repositoryChanged()
                                review.draft = nil
                            } }
                        }.primaryButton(palette)
                        Button("Cancel") { review.draft = nil }.rowAction(palette)
                    }
                } else {
                    HStack {
                        Button("Review addition") {
                            Task { await review.perform { review.draft = try await model.repositories.faq(entry) } }
                        }.secondaryButton(palette)
                        Button("Dismiss proposal") {
                            Task { await review.perform { try docs.recentQuestions.finishDocumentation(entry.id) } }
                        }.rowAction(palette)
                    }
                }
            } else if entry.documentationReviewed != true,
                      entry.sources.contains(where: { $0.path.hasPrefix("repositories/repo-") && $0.path.contains("/docs/") }) {
                Button("Check for a docs suggestion") {
                    Task { await review.perform { try await docs.chat.reassessDocumentation(entry) } }
                }.rowAction(palette)
            } else if entry.documentationReviewed == true, entry.documentation == nil {
                Text("No documentation addition suggested").font(.caption).foregroundStyle(palette.muted)
            }
            if review.busy { ProgressView().controlSize(.small) }
            if let error = review.error { Text(error).font(.callout).textSelection(.enabled) }
        }
        .disabled(review.busy)
    }
}
