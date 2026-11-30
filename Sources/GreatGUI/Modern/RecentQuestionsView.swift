import SwiftUI
import TerminalDesign

struct RecentQuestionsView: View {
    @Environment(AppModel.self) private var model
    let docs: DocsLibrary
    let palette: Palette

    var body: some View {
        if docs.recentQuestions.entries.isEmpty {
            EmptyState(palette: palette, title: "No recent questions yet",
                       text: "Ask Docs where something lives or how it works. Reusable answers appear here with their sources.") {
                Button("Ask Docs") { docs.askDocs() }.secondaryButton(palette)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(docs.recentQuestions.entries) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(entry.provider.title).sectionLabel(palette)
                                Spacer()
                                Text(entry.updated, style: .date).foregroundStyle(palette.muted)
                            }
                            Text(entry.question).font(.headline)
                            Text(entry.summary).textSelection(.enabled)
                            ForEach(entry.sources) { source in
                                Button(source.title) {
                                    Task { await docs.openCitation(source, repositories: model.repositories) }
                                }.rowAction(palette)
                            }
                            DocumentationProposalView(entry: entry, docs: docs, palette: palette)
                            if !entry.suggestion.isEmpty, entry.dismissed != entry.suggestion {
                                Divider()
                                Text("Suggested follow-up").sectionLabel(palette)
                                Text(entry.suggestion)
                                HStack {
                                    Button("Use in chat") {
                                        docs.chat.provider = entry.provider
                                        docs.chat.draft = entry.suggestion
                                        docs.showingChat = true
                                        if let source = entry.sources.first { docs.openSource(source.path, fragment: source.fragment) }
                                    }.secondaryButton(palette)
                                        .disabled(docs.chat.asking || !docs.chat.draft.isEmpty)
                                    Button("Dismiss") {
                                        do { try docs.recentQuestions.dismiss(entry) }
                                        catch { docs.chat.reportError(error.localizedDescription) }
                                    }.rowAction(palette)
                                }
                            }
                        }.padding(16).panel(palette)
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
