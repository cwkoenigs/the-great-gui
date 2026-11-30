import AppKit
import SwiftUI
import TerminalDesign

@MainActor protocol ScaffoldFileEditing: AnyObject {
    var editRequest: ScaffoldPreview.Request? { get }
    var editingAvailable: Bool { get }
    var fileStructureAvailable: Bool { get }
    var fileMovesAvailable: Bool { get }
    var editConflict: String? { get }
    func discardConflictingEdits() throws
    func setEditorOpen(_ open: Bool) throws
    func saveProject(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) throws
    func saveTemplate(file: ScaffoldPreview.File, content: String, for input: ScaffoldPreview.Request) async throws
    func addProject(path: String, content: String, for input: ScaffoldPreview.Request) async throws
    func addTemplate(path: String, content: String, for input: ScaffoldPreview.Request) async throws
    func removeProject(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) throws
    func removeTemplate(file: ScaffoldPreview.File, for input: ScaffoldPreview.Request) async throws
    func moveProject(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws
    func moveTemplate(file: ScaffoldPreview.File, to path: String, for input: ScaffoldPreview.Request) async throws
}

extension ScaffoldPreview: ScaffoldFileEditing {}
extension ProjectGuide: ScaffoldFileEditing {}

enum ScaffoldEditScope {
    case project, template
}

enum ScaffoldFileAction {
    case edit(ScaffoldPreview.File)
    case add
    case remove(ScaffoldPreview.File)
    case move(ScaffoldPreview.File)
}

@MainActor final class ScaffoldEditDraft: Identifiable, ObservableObject {
    let id = UUID()
    @Published var scope: ScaffoldEditScope {
        didSet {
            guard scope != oldValue, case .move = action else { return }
            moveDestinations[oldValue] = newPath
            newPath = moveDestinations[scope] ?? path
        }
    }
    private var moveDestinations: [ScaffoldEditScope: String] = [:]
    let input: ScaffoldPreview.Request
    let action: ScaffoldFileAction
    let initialText: String
    @Published var newPath = ""
    @Published var text: String
    @Published var error: String?
    @Published var saving = false
    @Published var saved = false

    init?(action: ScaffoldFileAction, scope: ScaffoldEditScope, input: ScaffoldPreview.Request) {
        self.scope = scope
        self.input = input
        self.action = action
        switch (action, scope) {
        case (.edit(let file), .project):
            guard file.editable == true else { return nil }
            initialText = file.conflictingEdit ?? file.content
        case (.edit(let file), .template):
            guard let template = file.template else { return nil }
            initialText = template.content
        case (.add, _):
            initialText = ""
        case (.remove(let file), _), (.move(let file), _):
            guard file.removable == true, scope == .project || file.template != nil else { return nil }
            initialText = ""
        }
        text = initialText
        if case .move = action { newPath = path }
    }

    var path: String {
        switch action {
        case .add: return newPath
        case .edit(let file), .remove(let file), .move(let file):
            return scope == .template ? (file.template?.path ?? "") : file.path
        }
    }

    var title: String {
        switch action {
        case .edit: return scope == .project ? "Edit project file" : "Edit scaffold template"
        case .add: return "Add File"
        case .remove: return "Remove File?"
        case .move: return "Rename or Move File"
        }
    }

    var saveTitle: String {
        switch action {
        case .edit: return scope == .project ? "Apply to this project" : "Save scaffold template"
        case .add: return scope == .project ? "Add to this project" : "Add to scaffold"
        case .remove: return scope == .project ? "Remove from this project" : "Remove from scaffold"
        case .move:
            let sameFolder = (newPath as NSString).deletingLastPathComponent == (path as NSString).deletingLastPathComponent
            let verb = sameFolder ? "Rename" : "Move"
            return scope == .project ? "\(verb) in this project" : "\(verb) in scaffold"
        }
    }

    var changed: Bool {
        if case .move = action { return newPath != path }
        return text != initialText || !newPath.isEmpty
    }
    var conflictFile: ScaffoldPreview.File? {
        guard case .edit(let file) = action, scope == .project, file.conflictingEdit != nil else { return nil }
        return file
    }
    var canSave: Bool {
        guard !saved else { return false }
        switch action {
        case .edit: return changed || conflictFile != nil
        case .add: return !newPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .remove(let file): return file.removable == true && (scope == .project || file.template != nil)
        case .move(let file):
            return changed && !newPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && file.removable == true && (scope == .project || file.template != nil)
        }
    }
}

/// The sheet belongs to the screen so a refreshed file list cannot dismiss an edit in progress.
@MainActor final class ScaffoldEditor: ObservableObject {
    @Published private(set) var draft: ScaffoldEditDraft?
    @Published var error: String?
    private var source: (any ScaffoldFileEditing)?
    private var leavingScreen = false

    func open(_ scope: ScaffoldEditScope, file: ScaffoldPreview.File, source: any ScaffoldFileEditing) {
        present(.edit(file), scope: scope, source: source)
    }

    func addFile(source: any ScaffoldFileEditing) {
        guard source.fileStructureAvailable else { return }
        present(.add, scope: .project, source: source)
    }

    func removeFile(_ file: ScaffoldPreview.File, source: any ScaffoldFileEditing) {
        guard source.fileStructureAvailable else { return }
        present(.remove(file), scope: .project, source: source)
    }

    func moveFile(_ file: ScaffoldPreview.File, source: any ScaffoldFileEditing) {
        guard source.fileMovesAvailable else { return }
        present(.move(file), scope: .project, source: source)
    }

    private func present(_ action: ScaffoldFileAction, scope: ScaffoldEditScope, source: any ScaffoldFileEditing) {
        guard draft == nil, source.editingAvailable, let input = source.editRequest,
              let draft = ScaffoldEditDraft(action: action, scope: scope, input: input) else { return }
        do {
            try source.setEditorOpen(true)
            self.source = source
            self.draft = draft
            leavingScreen = false
        } catch { self.error = error.localizedDescription }
    }

    func save() async {
        guard let draft, let source, draft.canSave, !draft.saving else { return }
        draft.saving = true
        draft.error = nil
        do {
            switch (draft.action, draft.scope) {
            case (.edit(let file), .project): try source.saveProject(file: file, content: draft.text, for: draft.input)
            case (.edit(let file), .template): try await source.saveTemplate(file: file, content: draft.text, for: draft.input)
            case (.add, .project): try await source.addProject(path: draft.newPath, content: draft.text, for: draft.input)
            case (.add, .template): try await source.addTemplate(path: draft.newPath, content: draft.text, for: draft.input)
            case (.remove(let file), .project): try source.removeProject(file: file, for: draft.input)
            case (.remove(let file), .template): try await source.removeTemplate(file: file, for: draft.input)
            case (.move(let file), .project): try await source.moveProject(file: file, to: draft.newPath, for: draft.input)
            case (.move(let file), .template): try await source.moveTemplate(file: file, to: draft.newPath, for: draft.input)
            }
            draft.saved = true
            draft.saving = false
            dismiss()
        } catch {
            draft.saving = false
            draft.error = error.localizedDescription
            if leavingScreen { dismiss() }
        }
    }

    func dismiss() {
        guard let draft, !draft.saving else { return }
        do { try source?.setEditorOpen(false) }
        catch {
            if source?.editingAvailable == true && !leavingScreen {
                draft.error = error.localizedDescription
                return
            }
        }
        source = nil
        self.draft = nil
    }

    func screenClosed() {
        leavingScreen = true
        dismiss()
    }
}

struct ScaffoldEditPresentation: ViewModifier {
    @ObservedObject var editor: ScaffoldEditor
    let palette: Palette

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { editor.draft }, set: { if $0 == nil { editor.dismiss() } })) { draft in
                ScaffoldEditorSheet(draft: draft, editor: editor, palette: palette)
            }
            .alert("Scaffold editor", isPresented: Binding(get: { editor.error != nil },
                                                          set: { if !$0 { editor.error = nil } })) {
                Button("OK") { editor.error = nil }
            } message: { Text(editor.error ?? "") }
            .onDisappear { editor.screenClosed() }
    }
}

struct ScaffoldEditConflict: View {
    let source: any ScaffoldFileEditing
    let editor: ScaffoldEditor
    let palette: Palette

    @ViewBuilder var body: some View {
        if let conflict = source.editConflict {
            HStack {
                NoteLine(note: .init(ok: false, text: "Project edits need attention", fix: conflict), palette: palette)
                Button("Discard conflicting edits") {
                    do { try source.discardConflictingEdits() }
                    catch { editor.error = error.localizedDescription }
                }.secondaryButton(palette)
            }
        }
    }
}

private struct ScaffoldEditorSheet: View {
    @ObservedObject var draft: ScaffoldEditDraft
    let editor: ScaffoldEditor
    let palette: Palette

    var body: some View {
        SheetFrame(palette: palette, title: draft.title, width: showsContents ? 720 : 540,
                   height: showsContents ? 570 : (removing ? 300 : 380)) {
            EmptyView()
        } content: {
            switch draft.action {
            case .add:
                scopePicker(label: "Add to", templateAllowed: true)
                destination(label: draft.scope == .project ? "Project file path" : "Template file path")
            case .remove(let file):
                scopePicker(label: "Remove from", templateAllowed: file.template != nil)
                path
            case .edit:
                path
            case .move(let file):
                scopePicker(label: "Move in", templateAllowed: file.template != nil)
                LabeledField(palette: palette, label: "Current path") { path }
                destination(label: "New path")
            }
            Text(scopeDescription).font(.callout).foregroundStyle(palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let error = draft.error {
                NoteLine(note: .init(ok: false, text: "Edit needs attention", fix: error), palette: palette)
            }
            if let conflict = draft.conflictFile {
                Text("Updated scaffold output").sectionLabel(palette)
                ScrollView([.horizontal, .vertical]) {
                    Text(verbatim: conflict.content).font(Palette.mono).textSelection(.enabled).padding(8)
                }.frame(maxWidth: .infinity, minHeight: 80, maxHeight: 100, alignment: .topLeading)
                    .codeBlock(palette)
                Text("Your previous project edit").sectionLabel(palette)
            }
            if showsContents {
                if case .add = draft.action { Text("File contents").sectionLabel(palette) }
                ScaffoldSourceText(text: $draft.text, palette: palette, editable: !draft.saving && !draft.saved)
                    .frame(height: editorHeight).codeBlock(palette)
            }
        } actions: {
            Button(draft.saved ? "Close" : (draft.changed ? "Discard changes" : "Cancel")) { editor.dismiss() }
                .secondaryButton(palette).disabled(draft.saving)
            if removing {
                Button(draft.saving ? "Removing…" : draft.saveTitle, role: .destructive) { Task { await editor.save() } }
                    .rowAction(palette, destructive: true).disabled(!draft.canSave || draft.saving)
            } else {
                Button(draft.saving ? "Saving…" : draft.saveTitle) { Task { await editor.save() } }
                    .primaryButton(palette).keyboardShortcut("s").disabled(!draft.canSave || draft.saving)
            }
        }
        .interactiveDismissDisabled(draft.changed || draft.saving)
        .onChange(of: draft.scope) { draft.error = nil }
        .onChange(of: draft.newPath) { draft.error = nil }
    }

    private var removing: Bool {
        if case .remove = draft.action { return true }
        return false
    }

    private var showsContents: Bool {
        switch draft.action {
        case .add, .edit: return true
        case .remove, .move: return false
        }
    }

    private var editorHeight: CGFloat {
        if case .add = draft.action { return 220 }
        return draft.conflictFile == nil ? 345 : 190
    }

    private var path: some View {
        Text(verbatim: draft.path).font(Palette.mono).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func destination(label: String) -> some View {
        LabeledField(palette: palette, label: label, hint: draft.scope == .project ? "Relative to the new project."
                     : "Relative to the scaffold’s files folder. Use __package__ for the project’s Python package.") {
            TextField("docs/notes.md", text: $draft.newPath)
                .font(Palette.mono).fieldBox(palette).accessibilityLabel(label)
                .disabled(draft.saving || draft.saved)
        }
    }

    private func scopePicker(label: String, templateAllowed: Bool) -> some View {
        Picker(label, selection: $draft.scope) {
            Text("This project").tag(ScaffoldEditScope.project)
            if templateAllowed { Text("Reusable scaffold").tag(ScaffoldEditScope.template) }
        }.pickerStyle(.menu).fixedSize().disabled(draft.saving || draft.saved)
    }

    private var scopeDescription: String {
        switch (draft.action, draft.scope) {
        case (.remove, .project): return "Create Project will leave this file out of the new project."
        case (.remove, .template): return "Removing this template from the local canon changes what future projects receive."
        case (.add, .project): return "Create Project will write this file with the contents below."
        case (.add, .template): return "Future projects will include this file. Use placeholders for values that vary by project."
        case (.edit, .project): return "Your edit will be written when you create this project."
        case (.edit, .template): return "Saving updates the local canon template used by future projects. Keep placeholders for values that vary by project."
        case (.move, .project): return "Create Project will write this file at the new path."
        case (.move, .template): return "Saving moves the local canon template. Future projects will use its new path."
        }
    }
}

/// Plain source editing with macOS selection, undo and paste, including literal tabs and quotes.
private struct ScaffoldSourceText: NSViewRepresentable {
    @Binding var text: String
    let palette: Palette
    let editable: Bool

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }
        func textDidChange(_ note: Notification) {
            if let view = note.object as? NSTextView { text.wrappedValue = view.string }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollablePlainDocumentContentTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindPanel = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.textContainerInset = NSSize(width: 8, height: 8)
        view.setAccessibilityLabel("File contents")
        view.delegate = context.coordinator
        view.drawsBackground = false
        scroll.drawsBackground = false
        view.font = TermFont.nsFont()
        view.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = $text
        view.textColor = NSColor(palette.ink)
        view.insertionPointColor = NSColor(palette.ink)
        view.isEditable = editable
        if view.string != text { view.string = text }
    }
}
