import SwiftUI
import TerminalDesign

struct CommandRecorderScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @FocusState private var promptFocused: Bool

    var body: some View {
        @Bindable var scratch = model.scratch
        let palette = Palette(scheme: scheme)
        Screen(palette: palette, kicker: "Terminal", title: "Record Commands") {
            Button("Back to Terminal") { model.destination = .terminal }.secondaryButton(palette)
            if scratch.phase == .ended {
                Button("New Session") { scratch.restart() }.secondaryButton(palette)
            }
            Button("Save as Command") { model.saveScratchAsCommand() }.primaryButton(palette)
                .disabled(scratch.selectedScript.isEmpty || scratch.phase == .running)
        } help: {
            Text("Run steps in one shell. Changes like cd carry over to later steps.")
            Text("Select the steps you want to keep. Save as Command opens the editor for review. Terminal output and replies typed in the terminal stay out of the saved command.")
            Text("Leaving this screen ends the recording shell. Your steps stay here until you start a new recording or quit.")
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if scratch.phase != .ended {
                    VStack(alignment: .leading, spacing: 0) {
                        let run = AppModel.RunState(id: scratch.id, name: "scratch", run: scratch.shellLoop,
                                                    cwd: scratch.directory, interactive: true,
                                                    env: model.terminalEnvironment)
                        TerminalPane(run: run, theme: palette.theme, mode: .capture(scratch)) { _ in }
                            .id(scratch.id)
                            .frame(minHeight: 140, maxHeight: .infinity)
                        HStack(spacing: TermFont.cellWidth) {
                            Text(Tokens.Glyph.prompt).foregroundStyle(palette.accent).accessibilityHidden(true)
                            TextField("Shell command", text: $scratch.input, prompt: Text("Type a shell command"))
                                .textFieldStyle(.plain)
                                .foregroundStyle(palette.theme.text)
                                .focused($promptFocused)
                                .disabled(scratch.phase != .ready)
                                .onSubmit { scratch.submit() }
                            Button("Run") { scratch.submit() }.rowAction(palette).disabled(!scratch.canSubmit)
                        }
                        .font(TermFont.font())
                        .padding(.horizontal, TermFont.cellWidth)
                        .frame(minHeight: TermFont.line * 2)
                        .background(palette.theme.bg)
                    }
                    .padding(8)
                    .codeBlock(palette)
                }

                switch scratch.phase {
                case .starting:
                    Text("Starting shell…").font(.caption).foregroundStyle(palette.muted)
                case .running:
                    Text("Running. If the command asks a question, reply in the terminal.").font(.caption).foregroundStyle(palette.muted)
                case .ended:
                    Text("The shell has ended. You can still save steps from this session.").font(.caption).foregroundStyle(palette.muted)
                case .ready:
                    if !scratch.input.isEmpty && !scratch.canSubmit {
                        Text("Enter one shell line up to \(ScratchSession.inputByteLimit) bytes.").font(.caption).foregroundStyle(palette.muted)
                    }
                }

                if !scratch.steps.isEmpty {
                    Text("Steps to save").sectionLabel(palette)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(scratch.steps) { step in
                                Toggle(isOn: Binding(get: { step.included }, set: { scratch.include(step.id, $0) })) {
                                    Text(step.command).font(Palette.mono).textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 135)
                }
            }
            .padding(24)
        }
        .onChange(of: scratch.phase) { _, phase in
            if phase == .ready { promptFocused = true }
        }
    }
}
