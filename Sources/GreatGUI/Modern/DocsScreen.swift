import AppKit
import SwiftUI
import TerminalDesign
import WebKit

struct DocsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @StateObject var handoff = HandoffReview()

    var body: some View {
        let palette = Palette(scheme: scheme)
        let docs = model.docs
        @Bindable var library = docs
        Screen(palette: palette, kicker: "Knowledge base", title: "Docs") {
            Menu("Repositories") {
                Button("Manage Repositories…") { model.destination = .repositories }
                if let repo = docs.currentRepository {
                    Section(repo) {
                        Button("Review Project Handoff…") { Task { await handoff.open(repo, in: model.repositories) } }
                        ForEach(RepositoryLibrary.Action.allCases, id: \.self) { action in
                            Button(action.title) { Task { await model.repositories.startCuration(action, in: repo) } }
                        }
                    }.disabled(model.repositories.session != nil || model.repositories.busy)
                }
            }.fixedSize()
            Button(docs.showingChat ? "Hide Chat" : "Ask Docs") {
                if docs.showingChat { docs.showingChat = false } else { docs.askDocs() }
            }.secondaryButton(palette)
            if docs.section == .reader, docs.url != nil {
                Button { docs.openInBrowser() } label: { Label("Open in Browser", systemImage: "arrow.up.right.square") }
                    .secondaryButton(palette)
            } else if docs.section == .reader {
                Button { docs.openReader() } label: { Label("Open Docs", systemImage: "book") }
                    .primaryButton(palette)
                    .disabled(docs.opening || docs.building)
            }
            Button { docs.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .secondaryButton(palette)
                .disabled(docs.building || docs.opening)
        } help: {
            Text("Refresh rebuilds the local knowledge base with ds-next. Use Open in Browser to read it in a separate window.")
                .font(.callout)
        } content: {
            VSplitView {
                VStack(alignment: .leading, spacing: 0) {
                    Tabs(palette: palette, values: DocsLibrary.Section.allCases, selection: $library.section) { $0.rawValue }
                        .padding(.horizontal, 24).padding(.vertical, 6)
                    ZStack {
                        reader(docs, palette)
                            .opacity(docs.section == .reader ? 1 : 0)
                            .allowsHitTesting(docs.section == .reader)
                            .accessibilityHidden(docs.section != .reader)
                        if docs.section == .recent { RecentQuestionsView(docs: docs, palette: palette) }
                    }
                }.frame(minHeight: 180, maxHeight: .infinity)
                if let session = model.repositories.session, let action = model.repositories.action {
                    RepositoryCurationPane(library: model.repositories, session: session, action: action, palette: palette)
                        .padding(12).frame(minHeight: 215, maxHeight: .infinity)
                } else if docs.showingChat {
                    DocsChatPane(palette: palette, docs: docs)
                        .frame(minHeight: 215, idealHeight: 260, maxHeight: .infinity)
                }
            }
        }
        .task(id: scenePhase == .active) {
            await docs.watchReader(catalog: model.repositories.docsCatalog)
        }
        .sheet(isPresented: Binding(get: { handoff.repository != nil }, set: { if !$0 { handoff.repository = nil } })) {
            HandoffReviewSheet(review: handoff, palette: palette)
        }
    }

    private func reader(_ docs: DocsLibrary, _ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if docs.building || docs.opening {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(docs.building ? "Building docs…" : "Opening docs…")
                }
                .font(.callout)
                .padding(.horizontal, 24).padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
            if let error = model.repositories.launchError {
                Text(verbatim: error).font(.callout).padding(.horizontal, 24)
            }
            if let note = docs.note, !note.ok {
                NoteLine(note: note, palette: palette).padding(.horizontal, 24).padding(.vertical, 12)
            }
            if let url = docs.pageURL {
                DocsWebView(url: url, revision: docs.revision, navigationRevision: docs.navigationRevision,
                            onPageChange: docs.observePage, onReviewHandoff: { repo in
                                Task { await handoff.open(repo, in: model.repositories) }
                            })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !docs.building && !docs.opening {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Knowledge base").font(.headline)
                    Text("Read registered repository docs, captures, standards, and team procedures.")
                        .foregroundStyle(palette.muted)
                }
                .font(.callout)
                .padding(24)
            }
        }
    }
}

struct DocsWebView: NSViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    let url: URL
    let revision: Int
    let navigationRevision: Int
    var onPageChange: (URL?) -> Void = { _ in }

    var onReviewHandoff: ((String) -> Void)?

    func makeCoordinator() -> Navigation { Navigation() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if onReviewHandoff != nil {
            configuration.userContentController.add(context.coordinator, name: "reviewHandoff")
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let navigation = context.coordinator
        webView.navigationDelegate = navigation
        navigation.urlObservation = webView.observe(\.url, options: [.new]) { [weak navigation] view, _ in
            let url = view.url
            Task { @MainActor in navigation?.onPageChange?(url) }
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let appearance: NSAppearance.Name = scheme == .dark ? .darkAqua : .aqua
        if webView.appearance?.name != appearance { webView.appearance = NSAppearance(named: appearance) }
        let navigation = context.coordinator
        navigation.onPageChange = onPageChange
        navigation.onReviewHandoff = onReviewHandoff
        if navigation.origin != url || navigation.navigationRevision != navigationRevision {
            navigation.origin = url
            navigation.navigationRevision = navigationRevision
            navigation.revision = revision
            webView.load(URLRequest(url: url))
        } else if navigation.revision != revision {
            navigation.revision = revision
            if webView.url != nil {
                webView.reloadFromOrigin()
            } else {
                webView.load(URLRequest(url: url))
            }
        }
    }

    final class Navigation: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var origin: URL?
        var revision = 0
        var navigationRevision = 0
        var urlObservation: NSKeyValueObservation?
        var onPageChange: ((URL?) -> Void)?

        var onReviewHandoff: ((String) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "reviewHandoff", message.body as? String == "review",
                  message.frameInfo.isMainFrame, let page = message.webView?.url, let origin,
                  message.frameInfo.securityOrigin.host == origin.host,
                  message.frameInfo.securityOrigin.protocol == origin.scheme,
                  message.frameInfo.securityOrigin.port == origin.port, page.scheme == origin.scheme,
                  page.host == origin.host, page.port == origin.port else { return }
            let parts = page.path.split(separator: "/")
            guard parts.count == 3, parts[0] == "repositories", parts[1].hasPrefix("repo-"),
                  parts[2] == "overview" else { return }
            onReviewHandoff?(String(parts[1].dropFirst(5)))
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let origin, let url = action.request.url, url.scheme == origin.scheme,
               url.host == origin.host, url.port == origin.port {
                if action.targetFrame == nil {
                    webView.load(action.request)
                    decisionHandler(.cancel)
                } else {
                    decisionHandler(.allow)
                }
                return
            }

            if action.navigationType == .linkActivated, let url = action.request.url,
               url.scheme == "https" || url.scheme == "http" {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}
