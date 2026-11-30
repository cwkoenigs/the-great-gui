import SwiftUI
import TerminalDesign

struct TerminalScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var scratch = model.scratch
        let palette = Palette(scheme: scheme)
        Screen(palette: palette, kicker: "Library", title: "Terminal") {
            Button("Record Commands") { model.destination = .recordCommands }.secondaryButton(palette)
            Button("Codex Helper") { scratch.openHelper() }.secondaryButton(palette)
        } help: {
            Text("Type directly in your login shell. Your working directory, running programs and scrollback stay here while you visit other screens.")
            Text("Use Record Commands to build a reusable command, or open Codex Helper to manage Great GUI.")
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                if let error = scratch.helperError {
                    Text(error).font(.callout).foregroundStyle(palette.warn)
                }
                LoginShellPane(location: .home, palette: palette)
            }
            .padding(16)
        }
        .sheet(item: $scratch.helper) { helper in
            let run = AppModel.RunState(id: helper.id, name: "Codex Helper", run: "", cwd: helper.directory,
                                        interactive: true, env: model.terminalEnvironment)
            SheetFrame(palette: palette, title: "Codex Helper",
                       footnote: scratch.helperExit ?? "Ask about Great GUI's commands or tools.",
                       width: 800, height: 570) {
                EmptyView()
            } content: {
                TerminalPane(run: run, theme: palette.theme, mode: .helper) { scratch.helperEnded($0, id: helper.id) }
                    .frame(height: 420).padding(8).codeBlock(palette)
            } actions: {
                Button("Close") { scratch.helper = nil }.secondaryButton(palette)
            }
        }
    }
}

struct LoginShellPane: View {
    @Environment(AppModel.self) private var model
    let location: AppModel.ShellLocation
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let shell = model.loginShells[location] {
                if let session = shell.terminalSession {
                    CommandTerminalPane(session: session, theme: palette.theme)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(8)
                        .codeBlock(palette)
                }
                if shell.status != .running {
                    HStack {
                        switch shell.status {
                        case .done(let code, _):
                            Text("Shell exited with status \(code).").font(.caption).foregroundStyle(palette.muted)
                        case .failed(let what, let fix):
                            Text("\(what) \(fix)").font(.callout).foregroundStyle(palette.warn)
                        default: EmptyView()
                        }
                        Button("New Shell") { model.startLoginShell(at: location) }.secondaryButton(palette)
                    }
                }
            }
        }
        .task(id: location) {
            if !Task.isCancelled && model.loginShells[location] == nil { model.startLoginShell(at: location) }
        }
    }
}
