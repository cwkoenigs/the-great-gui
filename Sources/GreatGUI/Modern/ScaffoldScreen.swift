import AppKit
import SwiftUI

struct ScaffoldScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @StateObject private var editor = ScaffoldEditor()

    var body: some View {
        @Bindable var preview = model.scaffoldPreview
        let palette = Palette(scheme: scheme)
        let input = preview.request
        Screen(palette: palette, kicker: "Library", title: "Scaffolds") {
            Button("Refresh") { Task { await preview.loadCatalog() } }
                .secondaryButton(palette).disabled(preview.loadingCatalog || preview.creating)
            Button("Create Project…") { chooseParent(preview) }
                .primaryButton(palette).disabled(!preview.canCreate)
        } help: {
            Text("Choose a scaffold from your local wiki. Edit the example answers to see the files ds-next would write for your project. Previewing keeps the files in memory.")
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if let message = preview.catalogError {
                    NoteLine(note: .init(ok: false, text: "Couldn’t load scaffolds", fix: message), palette: palette)
                } else if let catalog = preview.catalog {
                    if catalog.scaffolds.isEmpty {
                        Text("Your wiki has no accepted scaffolds.").foregroundStyle(palette.muted)
                    } else {
                        Picker("Scaffold", selection: $preview.selectedID) {
                            ForEach(catalog.scaffolds) { item in
                                Text(item.title).tag(item.id)
                            }
                        }.pickerStyle(.menu).fixedSize().disabled(preview.creating)
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(catalog.questions, id: \.key) { question in
                                LabeledField(palette: palette, label: question.label.capitalized) {
                                    TextField(question.label, text: Binding(
                                        get: { preview.answers[question.key] ?? "" },
                                        set: { preview.answers[question.key] = $0 }
                                    )).fieldBox(palette)
                                }
                            }
                        }
                        .disabled(preview.creating)
                        if preview.creating {
                            ProgressView("Creating project…").controlSize(.small)
                        } else if let creation = preview.creation {
                            HStack {
                                NoteLine(note: creation.note, palette: palette)
                                if creation.note.ok {
                                    Button("Show in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([creation.destination])
                                    }.secondaryButton(palette)
                                }
                            }
                        }
                        ScaffoldEditConflict(source: preview, editor: editor, palette: palette)
                        Divider()
                        if let message = preview.error {
                            NoteLine(note: .init(ok: false, text: "Couldn’t preview files", fix: message), palette: palette)
                        } else if preview.ready {
                            ScaffoldFileBrowser(files: preview.files, selectedPath: $preview.selectedPath, palette: palette,
                                                source: preview, editor: editor)
                        } else {
                            ProgressView("Rendering files…").controlSize(.small)
                        }
                    }
                } else {
                    ProgressView("Loading scaffolds…").controlSize(.small)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .modifier(ScaffoldEditPresentation(editor: editor, palette: palette))
        .task { if preview.catalog == nil { await preview.loadCatalog() } }
        .task(id: input) { if let input { await preview.preview(input) } }
    }

    private func chooseParent(_ preview: ScaffoldPreview) {
        guard preview.canCreate, let input = preview.request, let name = input.answers["name"] else { return }
        let panel = NSOpenPanel()
        panel.title = "Create Project"
        panel.message = "Choose the folder that will contain “\(name)”."
        panel.prompt = "Create Project"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        Task { await preview.create(input, in: parent) }
    }

    struct Row {
        let path: String
        let name: String
        let depth: Int
        let folder: Bool
    }

    static func rows(for files: [ScaffoldPreview.File]) -> [Row] {
        var rows: [Row] = [], folders = Set<String>()
        // Sort path components so every directory stays together, even beside "src-old".
        for file in files.sorted(by: { $0.path.split(separator: "/").lexicographicallyPrecedes($1.path.split(separator: "/")) }) {
            let parts = file.path.split(separator: "/")
            for (depth, part) in parts.enumerated() {
                let path = parts.prefix(depth + 1).joined(separator: "/")
                let folder = depth + 1 < parts.count
                if !folder || folders.insert(path).inserted {
                    rows.append(Row(path: path, name: String(part), depth: depth, folder: folder))
                }
            }
        }
        return rows
    }
}


struct ScaffoldFileBrowser: View {
    let files: [ScaffoldPreview.File]
    @Binding var selectedPath: String
    let palette: Palette
    let source: any ScaffoldFileEditing
    let editor: ScaffoldEditor
    var stacked = false

    var body: some View {
        if stacked {
            VSplitView {
                tree.frame(minHeight: 125, idealHeight: 185)
                reader.frame(minHeight: 100)
            }
        } else {
            HSplitView {
                tree.frame(minWidth: 150, idealWidth: 235, maxWidth: 310)
                reader.frame(minWidth: 230)
            }
        }
    }

    private var tree: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Project files · \(files.count)").sectionLabel(palette)
            if source.editingAvailable {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { fileActions }.fixedSize()
                    VStack(alignment: .leading, spacing: 5) { fileActions }
                }
                if !source.fileStructureAvailable {
                    Text("Update ds-next to add, move or remove files.").font(.caption).foregroundStyle(palette.muted)
                } else if !source.fileMovesAvailable {
                    Text("Update ds-next to rename or move files.").font(.caption).foregroundStyle(palette.muted)
                }
            }
            if files.isEmpty { Text("No project files").font(.callout).foregroundStyle(palette.muted) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ScaffoldScreen.rows(for: files), id: \.path) { row in
                        if row.folder {
                            Label(row.name, systemImage: "folder")
                                .foregroundStyle(palette.muted)
                                .padding(.leading, CGFloat(row.depth) * 12 + 6)
                        } else {
                            Button { selectedPath = row.path } label: {
                                Label(row.name, systemImage: "doc.text")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4).padding(.leading, CGFloat(row.depth) * 12 + 6)
                                    .selected(row.path == selectedPath, palette)
                            }
                            .buttonStyle(.plain).accessibilityLabel(row.path)
                            .accessibilityAddTraits(row.path == selectedPath ? .isSelected : [])
                        }
                    }
                }.font(.callout)
            }
        }
        .padding(.trailing, 10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var fileActions: some View {
        let selected = files.first { $0.path == selectedPath }
        Button("Add File…") { editor.addFile(source: source) }.rowAction(palette).disabled(!source.fileStructureAvailable)
        Button("Rename or Move…") {
            if let selected { editor.moveFile(selected, source: source) }
        }.rowAction(palette).disabled(!source.fileMovesAvailable || selected?.removable != true)
        Button("Remove File…") {
            if let selected { editor.removeFile(selected, source: source) }
        }.rowAction(palette, destructive: true).disabled(!source.fileStructureAvailable || selected?.removable != true)
    }

    @ViewBuilder private var reader: some View {
        if let file = files.first(where: { $0.path == selectedPath }) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: file.path).font(Palette.mono).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let original = file.movedFrom {
                    Text("Moved from \(original)").font(.caption).foregroundStyle(palette.muted).textSelection(.enabled)
                } else if file.isEdited {
                    Text(file.base == "" ? "Added to this project" : "Edited for this project")
                        .font(.caption).foregroundStyle(palette.muted)
                }
                if file.editable == true || file.template != nil {
                    ViewThatFits(in: .horizontal) {
                        HStack { editActions(file) }.fixedSize()
                        VStack(alignment: .leading) { editActions(file) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(!source.editingAvailable)
                }
                if file.template == nil && file.base != "" {
                    Text(file.editable == nil ? "Update ds-next to enable file editing." :
                         file.editable == false ? "ds-next maintains this project record." :
                         "ds-next generates this file. Choose a starter file to edit its reusable template.")
                        .font(.caption).foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ScrollView([.horizontal, .vertical]) {
                    Text(verbatim: file.content)
                        .font(Palette.mono).textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                        .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .defaultScrollAnchor(.topLeading, for: .alignment)
                .codeBlock(palette)
                .id(file.path)
            }.padding(.leading, 12).frame(minWidth: 230)
        }
    }

    @ViewBuilder private func editActions(_ file: ScaffoldPreview.File) -> some View {
        if file.editable == true {
            Button("Edit project file…") { editor.open(.project, file: file, source: source) }
                .rowAction(palette)
        }
        if file.template != nil {
            Button("Edit scaffold template…") { editor.open(.template, file: file, source: source) }
                .rowAction(palette)
        }
    }
}
