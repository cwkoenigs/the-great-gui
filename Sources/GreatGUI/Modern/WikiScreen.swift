import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct WikiScreen: View {
    @Bindable var library: WikiLibrary
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    private var palette: Palette { Palette(scheme: scheme) }

    var body: some View {
        Screen(palette: palette, kicker: "Library", title: "Wiki") {
            Menu("Project library") {
                Button("Browse repositories…") { app.destination = .repositories }
                Button("Project guidance") { Task { await library.mountProject(nil) } }
                if library.showingProjectLibrary {
                    Button("Refresh project pages") { Task { await library.refreshProjectPages() } }
                    Button("Personal notes only") { library.unmountProject() }
                }
            }.disabled(library.editing || library.busy)
            Button("New page") { library.startNew() }.primaryButton(palette)
                .disabled(library.editing || library.busy || library.state == nil)
        } help: {
            Text("Pages are Markdown files on this Mac. Follow a [[link]] to read or create its page. Sources keeps original files. Ask and Review use the on-device model.")
            Text(verbatim: library.vault.root.path).font(.caption.monospaced()).textSelection(.enabled)
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                Tabs(palette: palette, values: WikiLibrary.Tab.allCases, selection: $library.tab) { $0.rawValue }
                    .padding(.horizontal, 22).padding(.vertical, 9).disabled(library.editing)
                Divider()
                if !library.error.isEmpty {
                    HStack {
                        Text(verbatim: library.error).foregroundStyle(palette.err).textSelection(.enabled)
                        Spacer()
                        Button("Dismiss") { library.error = "" }.rowAction(palette)
                    }.padding(10)
                }
                if !library.status.isEmpty {
                    HStack {
                        if library.busy { ProgressView().controlSize(.small) }
                        Text(verbatim: library.status)
                    }.font(.callout).foregroundStyle(palette.muted).padding(10)
                }
                switch library.tab {
                case .pages: pages
                case .sources: sources
                case .graph: WikiGraph(pages: library.state?.pages ?? [], selection: library.selection, palette: palette, open: library.open)
                case .ask: questions
                case .review: review
                case .files: files
                }
            }.writingToolsBehavior(.disabled)
        }
        .onAppear { library.reload() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await library.refreshProjectPages()
            await library.observeFiles()
        }
    }

    private var pages: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 10) {
                Text(library.search.isEmpty ? "All pages" : "Search results").sectionLabel(palette)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(library.matches) { page in
                            Button { library.open(page.title) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: page.title).font(.headline).lineLimit(2)
                                    Text(verbatim: page.summary).font(.caption).foregroundStyle(palette.muted).lineLimit(2)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                    .selected(page.title == library.selection, palette)
                            }.buttonStyle(.plain)
                        }
                        if library.matches.isEmpty && !library.search.isEmpty { Text("No matching pages.").foregroundStyle(palette.muted) }
                    }
                }
            }.padding(12).frame(minWidth: 150, idealWidth: 220, maxWidth: 295).disabled(library.editing)
            if library.editing {
                VStack(alignment: .leading, spacing: 10) {
                    if library.newPage { TextField("Page title", text: $library.title).fieldBox(palette) }
                    else { Text(verbatim: library.title).heading(palette, 20) }
                    TextEditor(text: $library.draft).font(.body.monospaced()).fieldBox(palette).accessibilityLabel("Markdown")
                    HStack {
                        Button("Cancel") { library.cancelEdit() }.secondaryButton(palette)
                        Spacer()
                        Button("Save page") { library.save() }.primaryButton(palette).keyboardShortcut("s")
                    }
                }.padding(18)
            } else if let page = library.selectedPage {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: page.title).heading(palette, 23)
                            Spacer()
                            if page.project == nil {
                                Button("Edit") { library.edit() }.secondaryButton(palette).disabled(library.busy)
                            }
                        }
                        WikiText(markdown: Self.withoutTitle(page), library: library, palette: palette)
                        if let original = library.state?.sources.first(where: { "Source - " + $0 == page.title }) {
                            Button("Read original source") {
                                library.tab = .sources
                                Task { await library.selectSource(original) }
                            }.rowAction(palette)
                        }
                        Divider()
                        Text("Backlinks").sectionLabel(palette)
                        let incoming = library.state?.backlinks(to: page.title) ?? []
                        if incoming.isEmpty { Text("No pages link here yet.").font(.callout).foregroundStyle(palette.muted) }
                        ForEach(incoming) { link in
                            Button { library.open(link.title) } label: { Label(link.title, systemImage: "arrow.turn.up.left") }
                                .rowAction(palette)
                        }
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minWidth: 220)
            } else {
                EmptyState(palette: palette, title: "Your first page", text: "Start with a note, or import a local source to build linked pages.") {
                    Button("Write a note") { library.startNew() }.primaryButton(palette)
                    Button("Add a source") { library.tab = .sources }.secondaryButton(palette)
                }
            }
        }
    }

    private static func withoutTitle(_ page: WikiPage) -> String {
        let lines = page.content.components(separatedBy: "\n")
        if page.frontmatter.components(separatedBy: "\n").contains("marp: true") { return "---\nmarp: true\n---\n" + page.content }
        if lines.first == "# " + page.title || ([.comparison, .analysis].contains(page.kind) && lines.first?.hasPrefix("# ") == true) {
            return lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines)
        }
        return page.content
    }

    private var sources: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                Button("Import local file…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = false
                    panel.allowedContentTypes = [.plainText, .pdf, .png, .jpeg, .tiff, .heic, .commaSeparatedText,
                                                 UTType(filenameExtension: "md") ?? .plainText, .json]
                    if panel.runModal() == .OK, let url = panel.url { Task { await library.importFile(url) } }
                }.secondaryButton(palette)
                Button("Import image attachment…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
                    if panel.runModal() == .OK, let url = panel.url { Task { await library.importFile(url, attachment: true) } }
                }.rowAction(palette)
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(library.state?.sources ?? [], id: \.self) { name in
                            Button { Task { await library.selectSource(name) } } label: {
                                Text(verbatim: name).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(7).selected(name == library.selectedSource, palette)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(12).frame(minWidth: 155, idealWidth: 220, maxWidth: 295).disabled(library.busy)
            VStack(alignment: .leading, spacing: 12) {
                if let name = library.selectedSource {
                    Text(verbatim: name).heading(palette, 20)
                    if let summary = library.state?.page("Source - " + name) {
                        Button("Open source summary") { library.open(summary.title) }.rowAction(palette)
                    } else {
                        if !library.takeaways.isEmpty {
                            Text("Takeaways").sectionLabel(palette)
                            ScrollView {
                                Text(verbatim: library.takeaways).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            TextField("What should the wiki emphasize or reconsider?", text: $library.guidance, axis: .vertical)
                                .fieldBox(palette).disabled(library.busy)
                            HStack {
                                Button("Discuss feedback") { Task { await library.discuss() } }.secondaryButton(palette)
                                    .disabled(library.busy || library.guidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                Button("File into wiki") { Task { await library.ingest() } }.primaryButton(palette)
                                    .disabled(library.busy || !library.guidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        } else {
                            Button("Review takeaways") { Task { await library.discuss() } }.primaryButton(palette)
                                .disabled(library.busy || library.modelStatus != nil || library.sourcePreview.isEmpty)
                        }
                        modelNotice
                    }
                    Divider()
                    ScrollView { Text(verbatim: library.sourcePreview).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                } else {
                    Text("Import a local source").heading(palette, 20)
                    Text("Choose a text file, PDF, or image with text. Ingest creates a summary and updates related pages while preserving the original file.")
                        .foregroundStyle(palette.muted)
                }
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    @ViewBuilder private var modelNotice: some View {
        if let reason = library.modelStatus { Text(verbatim: reason).font(.callout).foregroundStyle(palette.muted) }
    }
    private var questions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Ask a question about these pages", text: $library.question, axis: .vertical).fieldBox(palette)
                Button("Ask") { Task { await library.ask() } }.primaryButton(palette).accessibilityLabel("Ask wiki")
                    .disabled(library.busy || library.modelStatus != nil || library.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || library.state?.pages.isEmpty != false)
            }
            Picker("Answer format", selection: $library.answerFormat) {
                ForEach(WikiAssistant.AnswerFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu).disabled(library.busy)
            modelNotice
            if library.state?.pages.isEmpty == true { Text("Add a page or ingest a source to ask about it.").foregroundStyle(palette.muted) }
            if !library.answer.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(verbatim: library.answeredQuestion).heading(palette, 19)
                        WikiText(markdown: library.answer, library: library, palette: palette)
                        Button("Save answer as page…") {
                            library.fileAnswer()
                        }.secondaryButton(palette).disabled(library.busy)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(20)
    }
    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check links, orphan pages, conflicting claims, and gaps in the evidence.").foregroundStyle(palette.muted)
            Button("Review wiki") { library.startReview() }.secondaryButton(palette)
                .disabled(library.busy || library.state?.pages.isEmpty != false)
            if let task = library.reviewTask {
                Button("Cancel review") { task.cancel() }.rowAction(palette)
            }
            modelNotice
            if !library.report.isEmpty {
                ScrollView { WikiText(markdown: library.report, library: library, palette: palette) }
                Button("Save review as page…") { library.startNew(body: library.report) }.secondaryButton(palette).disabled(library.busy)
            }
        }.padding(20)
    }
    private var files: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ForEach(["Index", "Activity", "Schema", "Revisions"], id: \.self) { name in
                    Button(name) {
                        library.file = name
                        if name == "Revisions" { Task { await library.readRevisions() } }
                    }.secondaryButton(palette).disabled(library.file == name || library.schemaDraft != nil || library.busy)
                }
                Spacer()
                Button("Reload from disk") { library.reload() }.rowAction(palette)
            }
            if library.file == "Revisions" {
                HStack {
                    TextField("Revision description", text: $library.revisionMessage).fieldBox(palette)
                    Button("Save local revision") { Task { await library.readRevisions(save: true) } }
                        .secondaryButton(palette).disabled(library.busy)
                }
                ScrollView { Text(verbatim: library.revisions).font(.body.monospaced()).textSelection(.enabled) }
            } else if library.file == "Schema", library.schemaDraft != nil {
                TextEditor(text: Binding(get: { library.schemaDraft ?? "" }, set: { library.schemaDraft = $0 }))
                    .font(.body.monospaced()).fieldBox(palette).disabled(library.busy)
                HStack {
                    TextField("Describe a change to the conventions", text: $library.schemaRequest).fieldBox(palette)
                    Button("Suggest wording") { Task { await library.suggestSchema() } }.secondaryButton(palette)
                        .disabled(library.busy || library.modelStatus != nil || library.schemaRequest.isEmpty)
                }
                HStack {
                    Button("Cancel") { library.schemaDraft = nil }.secondaryButton(palette)
                    Button("Save schema") { library.saveSchema() }.primaryButton(palette)
                }.disabled(library.busy)
            } else {
                if library.file == "Schema" {
                    Button("Edit conventions") { library.editSchema() }.rowAction(palette)
                }
                ScrollView {
                    WikiText(markdown: (library.file == "Index" ? library.state?.index :
                                        library.file == "Schema" ? library.state?.schema : library.state?.log) ?? "",
                             library: library, palette: palette)
                }
            }
        }.padding(20)
    }
}

/// Only wiki links become actions. Other Markdown links, raw HTML and remote images stay inert.
private struct WikiText: View {
    let markdown: String
    let library: WikiLibrary
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if markdown.contains("<!-- wiki-canvas -->") {
                let linked = WikiLinks.targets(in: markdown).compactMap { library.state?.page($0) }
                let center = "Answer · " + (library.answeredQuestion.isEmpty ? "Connections" : library.answeredQuestion)
                let node = WikiPage(title: center, body: linked.map { "[[\($0.title)]]" }.joined(separator: "\n"))
                WikiGraph(pages: [node] + linked.filter { $0.title != center }, selection: center, palette: palette) { target in
                    if target != center { library.open(target) }
                }.frame(height: 240)
            }
            if let table = answerTable {
                if markdown.contains("<!-- wiki-chart -->") { chart(table) }
                Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 9) {
                    ForEach(table.indices, id: \.self) { row in
                        GridRow {
                            ForEach(table[row].indices, id: \.self) { col in
                                Text(render(table[row][col])).fontWeight(row == 0 ? .semibold : .regular)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if row == 0 { Divider() }
                    }
                }
            } else if markdown.hasPrefix("---\nmarp: true\n---\n") {
                let slides = String(markdown.dropFirst("---\nmarp: true\n---\n".count)).components(separatedBy: "\n---\n")
                ForEach(slides.indices, id: \.self) { i in
                    Text(render(slides[i].trimmingCharacters(in: .newlines))).frame(maxWidth: .infinity, alignment: .leading)
                    if i + 1 < slides.count { Divider() }
                }
            } else {
                Text(render(markdown)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "wiki-page", let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value else { return .discarded }
                library.open(target)
                return .handled
            })
    }

    /// Render the portable answer table when it occupies the entire block. Freeform notes retain
    /// their surrounding Markdown even when they contain a table or code sample.
    private var answerTable: [[String]]? {
        let lines = markdown.components(separatedBy: .newlines).filter { !$0.isEmpty && $0 != "<!-- wiki-chart -->" }
        guard lines.count >= 2, lines.allSatisfy({ $0.hasPrefix("|") && $0.hasSuffix("|") }),
              lines[1].contains("---") else { return nil }
        let rows = lines.enumerated().filter { $0.offset != 1 }.map { _, line in
            line.dropFirst().dropLast().components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return rows.allSatisfy { $0.count == rows.first?.count } ? rows : nil
    }

    @ViewBuilder private func chart(_ table: [[String]]) -> some View {
        let rows = table.dropFirst().filter { $0.count == 4 && Double($0[1])?.isFinite == true }
        let units = Set(rows.map { $0[2] }).sorted()
        ForEach(units, id: \.self) { unit in
            let measures = Array(rows.filter { $0[2] == unit })
            Chart(measures.indices, id: \.self) { i in
                BarMark(x: .value(unit, Double(measures[i][1]) ?? 0),
                        y: .value("Item", measures.filter { $0[0] == measures[i][0] }.count > 1 ? measures[i][0] + " · " + measures[i][1] : measures[i][0])).foregroundStyle(palette.accent)
            }.chartXAxisLabel(unit).frame(minHeight: CGFloat(measures.count * 32 + 48))
        }
    }
    private func render(_ markdown: String) -> AttributedString {
        var output = AttributedString()
        var fence: String?
        for (index, raw) in markdown.components(separatedBy: "\n").enumerated() {
            if ["<!-- synthesis -->", "<!-- end synthesis -->", "<!-- wiki-canvas -->", "<!-- wiki-chart -->"].contains(raw) { continue }
            if index > 0 { output += AttributedString("\n") }
            if let marker = ["```", "~~~"].first(where: { raw.trimmingCharacters(in: .whitespaces).hasPrefix($0) }) {
                if fence == marker { fence = nil } else if fence == nil { fence = marker }
                continue
            }
            if fence != nil {
                var code = AttributedString(raw)
                code.font = Font.body.monospaced()
                output += code
                continue
            }
            let heading = raw.prefix { $0 == "#" }
            let isHeading = (1...6).contains(heading.count) && raw.dropFirst(heading.count).first == " "
            let line = isHeading ? String(raw.dropFirst(heading.count + 1)) : raw
            var start = line.startIndex
            var content = AttributedString()
            for link in WikiLinks.inLine(line) {
                content += inline(String(line[start..<link.range.lowerBound]))
                var label = AttributedString(link.label)
                var url = URLComponents()
                url.scheme = "wiki-page"
                url.queryItems = [URLQueryItem(name: "title", value: link.target)]
                label.link = url.url
                label.foregroundColor = palette.accent
                content += label
                start = link.range.upperBound
            }
            content += inline(String(line[start...]))
            if isHeading { content.font = Font.headline }
            output += content
        }
        return output
    }
    private func inline(_ text: String) -> AttributedString {
        // External destinations and image syntax are displayed literally, never passed to a web renderer.
        guard !text.contains("]("), !text.contains("<"),
              var value = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        value.link = nil
        return value
    }
}
