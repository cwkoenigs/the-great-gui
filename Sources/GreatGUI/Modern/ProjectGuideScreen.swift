import SwiftUI

struct ProjectGuideScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @StateObject private var editor = ScaffoldEditor()

    var body: some View {
        @Bindable var guide = model.projectGuide
        let palette = Palette(scheme: scheme)
        Screen(palette: palette, kicker: "Library", title: "New Project") {
            if guide.ended {
                Button("Start again") { guide.start() }.secondaryButton(palette)
            }
        } help: {
            Text("Choose a scaffold with the arrow keys and press Return. Fill in the project details to preview its files. Choose Create project and confirm the parent folder when you’re ready.")
        } content: {
            HSplitView {
                VStack(alignment: .leading, spacing: 8) {
                    if let session = guide.session {
                        CommandTerminalPane(session: session, theme: palette.theme)
                            .padding(6).codeBlock(palette)
                    }
                    ScaffoldEditConflict(source: guide, editor: editor, palette: palette)
                    if guide.failed {
                        Text("The guide stopped. See the terminal for details. If the command is missing, update ds-next and start again.")
                            .font(.callout).foregroundStyle(palette.muted)
                    }
                }.frame(minWidth: 310, maxWidth: .infinity, maxHeight: .infinity)
                if !guide.files.isEmpty || guide.editRequest != nil {
                    ScaffoldFileBrowser(files: guide.files, selectedPath: $guide.selectedPath, palette: palette,
                                        source: guide, editor: editor, stacked: true)
                        .padding(.leading, 8).frame(minWidth: 240, idealWidth: 300, maxWidth: 380)
                }
            }.padding(16)
        }
        .modifier(ScaffoldEditPresentation(editor: editor, palette: palette))
        .onAppear { if guide.session == nil { guide.start() } }
    }
}
