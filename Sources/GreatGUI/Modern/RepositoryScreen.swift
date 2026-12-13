import AppKit
import SwiftUI

struct RepositoryScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    private var library: RepositoryLibrary { app.repositories }
    private var palette: Palette { Palette(scheme: scheme) }

    var body: some View {
        @Bindable var library = library
        Screen(palette: palette, kicker: "Knowledge base", title: "Repositories") {
            Button("Refresh") {
                if library.section == .docs { app.docs.repositoryChanged() }
                Task { await library.refresh() }
            }.secondaryButton(palette)
                .disabled(library.busy || library.session != nil)
            Button("Register Repository…") { library.beginRegistration() }.primaryButton(palette)
                .disabled(library.busy || library.session != nil || library.catalog == nil)
        } help: {
            Text("Register a local Git checkout in your local wiki. Browse its Markdown, capture records, and incoming and outgoing connections. Refresh reads the current checkouts again.")
            Text("Terminal opens a login shell in the selected checkout. Type codex there to work in that repository.")
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if let error = library.error {
                    NoteLine(note: .init(ok: false, text: "Repository library", fix: error), palette: palette)
                }
                if let catalog = library.catalog, !catalog.entries.isEmpty {
                    HStack {
                        Picker("Repository", selection: Binding(get: { library.selected }, set: { id in
                            Task { await library.select(id) }
                        })) {
                            ForEach(catalog.entries) { entry in
                                Text(library.curationWatch.needsReview(library.watchID(entry.name)) ? entry.name + " · Review" : entry.name).tag(entry.name)
                            }
                        }.pickerStyle(.menu).fixedSize().disabled(library.busy || library.session != nil)
                        if let entry = library.entry {
                            let path = library.section == .terminal ? (entry.folder ?? entry.path) : entry.path
                            Text(verbatim: path).foregroundStyle(palette.muted)
                                .lineLimit(1).truncationMode(.middle).help(path)
                        }
                        if library.session == nil, let entry = library.entry {
                            Spacer()
                            Button("Open in Wiki") {
                                app.destination = .wiki
                                Task { await app.wiki.mountProject(entry.name) }
                            }.secondaryButton(palette).disabled(app.wiki.editing || app.wiki.busy || library.busy)
                            Button("Resume Project") {
                                app.docs.openSource("repositories/repo-" + entry.name + "/overview/", fragment: "resume-project")
                                app.destination = .docs
                            }.secondaryButton(palette)
                        }
                        if library.session == nil, let first = library.infrastructurePages.first {
                            if library.infrastructurePages.count == 1 {
                                Button("Infra Details") { library.openInfrastructure(first) }.secondaryButton(palette)
                                    .disabled(library.busy)
                            } else {
                                Menu("Infra Details") {
                                    ForEach(library.infrastructurePages) { page in
                                        Button(page.infrastructureEnvironment ?? page.title) { library.openInfrastructure(page) }
                                    }
                                }.fixedSize().disabled(library.busy)
                            }
                        }
                    }
                    if let offer = library.vercelOffer {
                        VercelSetupPanel(draft: offer, palette: palette)
                    } else if let message = library.vercelMessage {
                        Text(verbatim: message).font(.callout).textSelection(.enabled)
                    }
                    if let session = library.session, let action = library.action {
                        RepositoryCurationPane(library: library, session: session, action: action, palette: palette)
                    } else {
                        Tabs(palette: palette, values: RepositoryLibrary.Section.allCases, selection: $library.section) { $0.rawValue }
                        if library.section != .terminal && library.readingPage == nil { curationGuide }
                        if library.entry?.folder == nil && !library.busy {
                            Text("Local checkout unavailable. Use Register Repository… to locate it.")
                        }
                        if library.section == .terminal {
                            if let folder = library.entry?.folder {
                                LoginShellPane(location: .checkout(folder), palette: palette)
                            }
                        } else if let detail = library.detail {
                            if library.section == .captures, let warning = detail.captureWarning {
                                Text(verbatim: warning).font(.callout).foregroundStyle(palette.muted)
                            }
                            if library.section == .connections { connections(detail) }
                            else { documents }
                        }
                    }
                } else if library.catalog != nil {
                    Text("Register a checkout to add the first repository.")
                }
                if library.busy { ProgressView("Reading repositories…").controlSize(.small) }
                if library.session == nil && library.section != .terminal && library.readingPage == nil { Spacer(minLength: 0) }
            }.padding(20)
        }
        .sheet(isPresented: Binding(get: { library.enteringSource || library.candidate != nil }, set: { if !$0 { library.enteringSource = false; library.candidate = nil } })) {
            SheetFrame(palette: palette, title: "Register repository", width: 550, height: 450) {
                EmptyView()
            } content: {
                if library.enteringSource {
                    LabeledField(palette: palette, label: "Folder or Git URL",
                                 hint: "Use an existing checkout or clone a Git URL into Great GUI’s local project folder.") {
                        TextField("Folder path or Git URL", text: $library.source).fieldBox(palette)
                            .onSubmit { Task { await library.inspectSource() } }
                    }
                    Button("Choose Folder…") { chooseFolder() }.secondaryButton(palette)
                    if library.busy { ProgressView("Opening checkout…").controlSize(.small) }
                } else if let candidate = library.candidate {
                    Text(verbatim: candidate.folder).textSelection(.enabled)
                    LabeledField(palette: palette, label: "Registry name") {
                        TextField("Repository name", text: $library.name).fieldBox(palette)
                    }
                    LabeledField(palette: palette, label: "Group/project") {
                        TextField("group/project", text: $library.project).fieldBox(palette)
                    }
                    Toggle(library.vercelDetected ? "Vercel detected · Review Infra Details setup" : "Review Vercel Infra Details setup",
                           isOn: $library.reviewVercel)
                    Text("Register saves an entry in your local project wiki. This Mac remembers the checkout folder.")
                        .font(.callout).foregroundStyle(palette.muted)
                }
                if let error = library.sheetError { Text(verbatim: error).foregroundStyle(palette.err) }
            } actions: {
                Button("Cancel") { library.enteringSource = false; library.candidate = nil }.secondaryButton(palette)
                if library.enteringSource {
                    Button("Continue") { Task { await library.inspectSource() } }.primaryButton(palette)
                        .disabled(library.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("Register") { Task { await library.register() } }.primaryButton(palette)
                        .disabled(library.name.isEmpty || library.project.isEmpty)
                }
            }.disabled(library.busy).interactiveDismissDisabled(library.busy)
        }
        .task { if library.catalog == nil { await library.refresh() } }
        .task(id: library.section == .docs && library.detail != nil && library.session == nil) {
            if library.section == .docs, library.detail != nil, library.session == nil {
                await app.docs.watchReader(catalog: library.docsCatalog)
            }
        }
        .task(id: library.section == .docs ? app.docs.revision : nil) {
            if app.docs.revision > 0 {
                await library.refreshDocumentList(ifPublished: app.docs.publishedFiles(in: library.selected))
            }
        }
        .task(id: library.watchedDraftFiles) { await library.refreshWatchedDrafts() }
    }

    private var curationGuide: some View {
        let watch = library.curationWatch
        let id = library.watchID(library.selected)
        let watching = watch.isWatching(id)
        let pending = watch.status[id]?.drafts ?? library.listedDraftFiles.count
        let head = watch.changedHead(id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Curate this project").heading(palette, 16)
                Spacer()
                Toggle("Watch this project", isOn: Binding(get: { watching }, set: { enabled in
                    watch.set(id, folder: enabled ? library.entry?.folder : nil)
                })).toggleStyle(.switch).controlSize(.small)
                    .disabled(library.entry?.folder == nil && !watching)
                    .help("Check this checkout every 30 seconds while Great GUI is running. Reminders appear under Repositories.")
            }
            if let head {
                HStack {
                    Text("Checkout changed to " + head.prefix(7) + ". What did you learn, or what trade-off did you make?")
                    Button("Mark reviewed") { watch.markReviewed(id) }.rowAction(palette)
                }
            } else {
                Text("What would someone need to know next time? Capture a lesson, or record why you chose one approach over another.")
            }
            if pending == 0 && head == nil {
                Text("Capture saves a local draft. Use File Drafts in Wiki when you’re ready to keep it.").foregroundStyle(palette.muted)
            }
            if pending > 0 {
                Text("\(pending) local draft\(pending == 1 ? "" : "s") waiting. Choose File Drafts in Wiki to review them.")
            }
            if watching && watch.status[id] == nil {
                Text("Waiting for a readable checkout.").foregroundStyle(palette.muted)
            }
            HStack {
                ForEach([RepositoryLibrary.Action.capture, .decision, .flush], id: \.self) { action in
                    Button(action.title) { library.startCuration(action) }.secondaryButton(palette)
                }
                Menu("More") {
                    Button("Set Up Vercel Infra Details…") { library.offerVercel() }
                    ForEach([RepositoryLibrary.Action.changelog, .insight, .share], id: \.self) { action in
                        Button(action.title) { library.startCuration(action) }
                    }
                }.fixedSize()
            }.disabled(library.busy || library.entry?.folder == nil)
        }.font(.callout).padding(12).panel(palette)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a repository checkout"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let folder = panel.url {
            library.source = folder.path
            Task { await library.inspectSource() }
        }
    }

    @ViewBuilder private var documents: some View {
        if library.pages.isEmpty {
            Text(library.section == .docs ? "No Markdown documents found." : "No captures found for this repository.")
                .foregroundStyle(palette.muted)
        } else if let page = library.readingPage {
            repositoryArticle(page)
                .id(page.id)
        } else if library.section == .docs {
            fileList
        } else {
            HSplitView {
                fileList.frame(minWidth: 155, idealWidth: 220, maxWidth: 320)
                if let page = library.page {
                    RepositoryReader(page: page, palette: palette, select: { url in
                        guard let target = library.pages.first(where: { $0.file == url.standardizedFileURL.path }) else { return false }
                        library.query = ""
                        library.pageID = target.id
                        return true
                    }).id(page.id)
                }
            }
        }
    }

    private var fileList: some View {
        @Bindable var library = library
        return VStack(alignment: .leading) {
            TextField("Filter by title or path", text: $library.query).fieldBox(palette)
            if library.visiblePages.isEmpty { Text("No matching pages.").foregroundStyle(palette.muted) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(library.visiblePages) { page in
                        Button { library.selectPage(page) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: page.title)
                                    if page.kind != "Docs" { Text(page.kind).font(.caption).foregroundStyle(palette.muted) }
                                }
                                Spacer()
                                if page.kind == "Docs" { Image(systemName: "chevron.right").foregroundStyle(palette.muted) }
                            }.contentShape(Rectangle()).padding(5)
                                .selected(page.id == (library.section == .docs ? library.pageID : library.page?.id), palette)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func repositoryArticle(_ page: RepositoryLibrary.Page) -> some View {
        let docs = app.docs
        let article = docs.repositoryPageURL(in: library.selected, file: page.title)
        return VStack(alignment: .leading, spacing: 8) {
            Button { library.readingFile = nil } label: {
                Label("Back to Files", systemImage: "chevron.left")
            }.secondaryButton(palette)
            if let note = docs.note, !note.ok { NoteLine(note: note, palette: palette) }
            if docs.building || docs.opening {
                ProgressView(docs.building ? "Building docs…" : "Opening docs…").controlSize(.small)
            }
            if let article {
                DocsWebView(url: article, revision: docs.revision, navigationRevision: 0)
            } else if docs.url != nil && !docs.building && docs.note?.ok != false {
                Text("This file is missing from the built docs. Refresh to rebuild the reader.")
                    .foregroundStyle(palette.muted)
            }
        }
        .onAppear { docs.openReader() }
        .task(id: docs.url) {
            guard docs.url != nil, !docs.building else { return }
            let modified = try? URL(fileURLWithPath: page.file).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if article == nil || (modified ?? .distantPast) > (docs.builtAt ?? .distantPast) { docs.refresh() }
        }
    }

    private func connections(_ detail: RepositoryLibrary.Detail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let warning = detail.warning { Text(verbatim: warning).foregroundStyle(palette.muted) }
                if !detail.unavailable.isEmpty {
                    Text("Checkouts unavailable for this scan: " + detail.unavailable.joined(separator: ", ")).font(.callout)
                }
                ForEach([true, false], id: \.self) { outgoing in
                    Text(outgoing ? "Uses" : "Used by").sectionLabel(palette)
                    let edges = detail.edges.filter { (outgoing ? $0.from : $0.to) == library.selected }
                    if edges.isEmpty { Text("No recorded connections.").foregroundStyle(palette.muted) }
                    ForEach(Array(edges.enumerated()), id: \.offset) { _, edge in
                        let peer = outgoing ? edge.to : edge.from
                        VStack(alignment: .leading, spacing: 3) {
                            Button(peer) { Task { await library.select(peer) } }.rowAction(palette)
                                .disabled(library.busy || library.catalog?.entries.contains(where: { $0.name == peer }) != true)
                            Text(verbatim: edge.what).font(Palette.mono)
                            Text([edge.declared ? "Declared" : nil, edge.mentioned ? "Found in tracked files (\(edge.count))" : nil,
                                  edge.indexed ? "Last project index" : nil].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(palette.muted)
                            if !edge.where.isEmpty { Text(verbatim: edge.where.joined(separator: ", ")).font(.caption).textSelection(.enabled) }
                        }
                    }
                }
                if !detail.unresolved.isEmpty {
                    Text("Unresolved declarations").sectionLabel(palette)
                    ForEach(Array(detail.unresolved.enumerated()), id: \.offset) { _, edge in
                        Text(verbatim: "\(edge.repo) → \(edge.uses) · \(edge.what)")
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct VercelSetupPanel: View {
    @Environment(AppModel.self) private var app
    @Bindable var draft: VercelInfrastructure
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Set up Vercel Infra Details").heading(palette, 16)
            if let existing = app.existingInfraSchedule(for: draft) {
                Text(verbatim: existing + " is already in Scheduled for this checkout.")
                Button("Done") { app.repositories.vercelOffer = nil }.secondaryButton(palette)
            } else {
                HStack {
                    LabeledField(palette: palette, label: "Production hostname") {
                        TextField("reports.vercel.app", text: $draft.host).fieldBox(palette)
                    }
                    LabeledField(palette: palette, label: "Vercel team (optional)") {
                        TextField("Team slug or ID", text: $draft.scope).fieldBox(palette)
                    }
                    LabeledField(palette: palette, label: "Environment") {
                        TextField("production", text: $draft.environment).fieldBox(palette)
                    }
                }
                Text("Add a deployment section to " + draft.page + " once, then check the live deployment every five minutes. The record stays on this Mac.")
                    .font(.callout).foregroundStyle(palette.muted)
                if let problem = draft.problem { Text(verbatim: problem).foregroundStyle(palette.err) }
                HStack {
                    Button("Enable Infra Details") { Task { await app.repositories.acceptVercel(using: app) } }
                        .primaryButton(palette).disabled(draft.host.isEmpty || draft.environment.isEmpty)
                    Button("Not Now") { app.repositories.vercelOffer = nil }.secondaryButton(palette)
                    if app.repositories.busy { ProgressView().controlSize(.small) }
                }
            }
        }.padding(12).panel(palette).disabled(app.repositories.busy)
            .task(id: app.repositories.busy ? nil : ObjectIdentifier(draft)) {
                if !app.repositories.busy, app.existingInfraSchedule(for: draft) == nil { await draft.suggestProductionHost() }
            }
    }
}

private struct RepositoryReader: View {
    let page: RepositoryLibrary.Page
    let palette: Palette
    let select: (URL) -> Bool
    @StateObject private var document = RepositoryDocument()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: page.title).heading(palette, 20)
                Text(document.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(14)
        }.frame(minWidth: 220, maxWidth: .infinity)
        .environment(\.openURL, OpenURLAction { url in
            if url.isFileURL { return select(url) ? .handled : .discarded }
            return ["http", "https"].contains(url.scheme) ? .systemAction : .discarded
        })
        .task(id: page.file) { await document.load(page) }
    }
}

@MainActor final class RepositoryDocument: ObservableObject {
    @Published var body = AttributedString("")
    func load(_ page: RepositoryLibrary.Page) async {
        let result = await Task.detached { () -> AttributedString in
            let url = URL(fileURLWithPath: page.file)
            guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
                  url.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: page.root).standardizedFileURL.path + "/"),
                  let source = try? String(contentsOf: url, encoding: .utf8) else {
                return AttributedString("Could not read this page. Refresh the repository to reload its files.")
            }
            let parsed = try? AttributedString(markdown: source, options: .init(interpretedSyntax: .full), baseURL: url)
            guard let parsed else { return AttributedString(source) }
            var text = AttributedString("")
            for (intent, range) in parsed.runs[\.presentationIntent] {
                var block = AttributedString(parsed[range])
                for item in intent?.components ?? [] {
                    switch item.kind {
                    case .header: block.font = .headline
                    case .codeBlock: block.font = .system(.body, design: .monospaced)
                    case .listItem: text += AttributedString("• ")
                    default: break
                    }
                }
                text += block
                text += AttributedString("\n\n")
            }
            return text
        }.value
        if !Task.isCancelled { body = result }
    }
}

struct RepositoryCurationPane: View {
    let library: RepositoryLibrary
    let session: CommandTerminalSession
    let action: RepositoryLibrary.Action
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(action.title + " · " + library.selected).heading(palette, 18)
                Spacer()
                Button(library.sessionResult == nil ? "End Session & Refresh" : "Back to Reader") {
                    library.closeCuration()
                }.secondaryButton(palette).disabled(library.closingSession)
            }
            CommandTerminalPane(session: session, theme: palette.theme)
                .padding(6).codeBlock(palette).frame(maxHeight: .infinity)
            if let result = library.sessionResult { Text(result).font(.callout).foregroundStyle(palette.muted) }
        }
    }
}
