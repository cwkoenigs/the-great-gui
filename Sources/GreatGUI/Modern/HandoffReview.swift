import SwiftUI
import TerminalDesign

@MainActor
final class HandoffReview: ObservableObject {
    @Published var repository: String?
    @Published var original: RepositoryLibrary.Handoff?
    @Published var draft = ""
    @Published var busy = false
    @Published var error: String?

    func open(_ name: String, in library: RepositoryLibrary) async {
        guard !busy else { return }
        repository = name
        original = nil
        draft = ""
        error = nil
        busy = true
        defer { busy = false }
        do {
            let handoff = try await library.handoff(in: name)
            original = handoff
            draft = handoff.suggestedMarkdown ?? handoff.markdown ?? "# Project handoff\n\n## Last verified\n\n\n## Next step\n\n"
        } catch { self.error = error.localizedDescription }
    }

    func save(in library: RepositoryLibrary, docs: DocsLibrary) async {
        guard !busy, let repository, let original else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await library.handoff(in: repository, approving: draft, token: original.token, runID: original.runID)
            self.repository = nil
            docs.repositoryChanged()
        } catch { self.error = error.localizedDescription }
    }
}

struct HandoffReviewSheet: View {
    @ObservedObject var review: HandoffReview
    let palette: Palette
    @Environment(AppModel.self) private var app

    var body: some View {
        SheetFrame(palette: palette, title: "Review project handoff", width: 640, height: 520) {
            EmptyView()
        } content: {
            if let original = review.original {
                Text(verbatim: original.folder + "/docs/HANDOFF.md · " + original.branch)
                    .font(.callout).textSelection(.enabled)
                if let checks = original.tests {
                    DisclosureGroup("Test evidence (\(checks.count))") {
                        ForEach(checks.indices, id: \.self) { index in
                            let check = checks[index]
                            Text(verbatim: check.status.capitalized + " · " + check.name)
                            if !check.fact.isEmpty { Text(verbatim: check.fact).foregroundStyle(palette.muted) }
                        }
                    }.textSelection(.enabled)
                }
                if let saved = original.markdown {
                    DisclosureGroup("Current handoff") { Text(verbatim: saved).font(Palette.mono).textSelection(.enabled) }
                }
                LabeledField(palette: palette, label: "Proposed handoff", hint: original.draftSource.map { "Drafted from " + $0 + ". Review and edit before saving." } ?? "Review and edit the Markdown before saving.") {
                    TextEditor(text: $review.draft).font(Palette.mono).frame(minHeight: 200).fieldBox(palette)
                }
            }
            if review.busy { ProgressView().controlSize(.small) }
            if let error = review.error { Text(verbatim: error).foregroundStyle(palette.err).textSelection(.enabled) }
        } actions: {
            Button("Cancel") { review.repository = nil }.secondaryButton(palette)
            Button("Approve & Save") { Task { await review.save(in: app.repositories, docs: app.docs) } }
                .primaryButton(palette)
                .disabled(review.original == nil || (review.original?.runID == nil && review.draft == review.original?.markdown) || review.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.disabled(review.busy).interactiveDismissDisabled(review.busy)
    }
}
