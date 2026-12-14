import AppKit
import SwiftUI

struct WikiAssistantPane: View {
    let library: WikiLibrary
    let palette: Palette
    @Environment(AppModel.self) private var app
    private var chat: WikiConversation { library.assistant }

    private var page: WikiPage? {
        guard library.tab == .pages else { return nil }
        if library.editing {
            return WikiPage(title: library.title.isEmpty ? "Untitled draft" : library.title, body: library.draft)
        }
        if let file = library.selectedFile {
            let body = file == .schema ? library.schemaDraft ?? library.contents(of: file) : library.contents(of: file)
            return WikiPage(title: file.rawValue, body: body)
        }
        return library.selectedPage
    }

    var body: some View {
        @Bindable var chat = chat
        VStack(alignment: .leading, spacing: 10) {
            Tabs(palette: palette, values: [.cli(.codex), .cli(.cortex), .apple], selection: $chat.provider) { $0.title }
            Divider()
            switch chat.provider {
            case .apple: appleChat
            case .cli(let cli): terminal(cli)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func terminal(_ cli: DocsChat.Provider) -> some View {
        let run = chat.terminals[cli]
        if let session = run?.terminalSession {
            CommandTerminalPane(session: session, theme: palette.theme)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let page {
                Button("Copy page for \(cli.title)") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("[[\(page.title)]]\n\n\(page.body)", forType: .string)
                }.rowAction(palette).help("Paste the page into the CLI when you want to discuss it.")
            }
        } else {
            Text("Open \(cli.title) CLI in the wiki folder. It uses your existing account and provider settings.")
                .font(.callout).foregroundStyle(palette.muted)
        }
        if let run {
            switch run.status {
            case .running:
                Button("End session") { run.terminalSession?.terminal.terminate() }.rowAction(palette)
            case .failed(let what, let fix):
                Text(verbatim: what + " " + fix).font(.callout).foregroundStyle(palette.err)
            case .done: Text("Session ended.").font(.callout).foregroundStyle(palette.muted)
            default: EmptyView()
            }
        }
        if run?.status != .running {
            Button("Start \(cli.title) CLI") {
                chat.start(cli, vault: library.vault, environment: app.terminalEnvironment)
            }.primaryButton(palette)
        }
    }

    private var appleChat: some View {
        @Bindable var chat = chat
        return VStack(alignment: .leading, spacing: 10) {
            if let reason = library.modelStatus {
                Text(verbatim: reason).font(.callout).foregroundStyle(palette.muted)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(chat.turns) { turn in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: turn.question).font(.headline).textSelection(.enabled)
                                WikiText(markdown: turn.reply, library: library, palette: palette)
                                Button("Save reply as page…") { library.startNew(body: turn.reply) }
                                    .rowAction(palette).disabled(library.hasDraft || library.busy || library.state == nil)
                                Divider()
                            }.id(turn.id)
                        }
                        if let pending = chat.pending {
                            Text(verbatim: pending).font(.headline)
                            ProgressView("Replying on this Mac…").controlSize(.small).id("pending")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: chat.pending) {
                    if chat.pending != nil { scroll.scrollTo("pending", anchor: .bottom) }
                    else if let last = chat.turns.last { scroll.scrollTo(last.id, anchor: .bottom) }
                }
            }
            if !chat.error.isEmpty { Text(verbatim: chat.error).font(.callout).foregroundStyle(palette.err).textSelection(.enabled) }
            if let page {
                Text(verbatim: "Current page · " + page.title).font(.caption).foregroundStyle(palette.muted).lineLimit(2)
            }
            TextField("Message Apple on-device", text: $chat.draft, axis: .vertical)
                .lineLimit(1...5).fieldBox(palette).disabled(chat.pending != nil)
                .onSubmit(send)
            HStack {
                Button("Send", action: send).primaryButton(palette)
                    .disabled(chat.pending != nil || library.modelStatus != nil || library.state == nil ||
                              chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                if !chat.turns.isEmpty {
                    Button("New chat") { chat.newChat() }.rowAction(palette).disabled(chat.pending != nil)
                }
            }
        }
    }

    private func send() {
        guard let state = library.state, library.modelStatus == nil else { return }
        let context = page
        Task { await chat.send(state: state, page: context) }
    }
}
