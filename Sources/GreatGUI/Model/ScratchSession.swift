import Foundation
import Observation

/// One shell and the commands explicitly submitted through the scratch input.
@MainActor
@Observable
final class ScratchSession {
    struct Step: Identifiable {
        let id = UUID()
        let command: String
        var included = true
    }

    enum Phase: Equatable {
        case starting, ready, running, ended
    }

    struct Helper: Identifiable {
        let id = UUID()
        let directory: String
    }

    private(set) var id = UUID()
    private(set) var phase: Phase = .starting
    private(set) var steps: [Step] = []
    var input = ""
    var helper: Helper?
    private(set) var helperError: String?
    private(set) var helperExit: String?
    let directory: String
    @ObservationIgnored private var send: ((String) -> Void)?

    init(directory: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.directory = directory
    }

    /// Seed a private working folder on first launch. Later sessions keep personal edits to the guide.
    func openHelper(in folder: URL = URL.applicationSupportDirectory
        .appending(path: "com.cwkoenigs.the-great-gui/Helper", directoryHint: .isDirectory)) {
        guard helper == nil else { return }
        helperError = nil
        helperExit = nil
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let target = folder.appendingPathComponent("AGENTS.md")
            guard let source = Bundle.module.url(forResource: "AGENTS", withExtension: "md", subdirectory: "Helper") else {
                throw CocoaError(.fileNoSuchFile)
            }
            do { try fm.copyItem(at: source, to: target) }
            catch let error as CocoaError where error.code == .fileWriteFileExists {
                guard try target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                      fm.isReadableFile(atPath: target.path) else { throw error }
            }
            helper = Helper(directory: folder.path)
        } catch {
            helperError = "Could not prepare the Codex helper. " + error.localizedDescription
        }
    }

    func helperEnded(_ code: Int32?, id: UUID) {
        guard helper?.id == id else { return }
        switch code {
        case 0: helperExit = "Codex session ended."
        case 127: helperExit = "Codex CLI was not found. Open Tools to add and install it, then reopen the helper."
        case let code?: helperExit = "Codex exited with status \(code). See the terminal output above."
        case nil: helperExit = "Codex stopped. Check that your login shell and Codex CLI are available."
        }
    }

    /// The marker is invisible in the terminal and independent of the command's ordinary output.
    static let markerCode = 1337
    static let inputByteLimit = 900

    static func markerPayload(id: UUID) -> String { "GreatGUIScratch=\(id.uuidString)" }

    private var prefix: String { id.uuidString + ":" }

    var shellLoop: String {
        let marker = "printf '\\033]\(Self.markerCode);\(Self.markerPayload(id: id))\\007'"
        return """
        /bin/stty -echo
        \(marker)
        while IFS= read -r _great_gui_scratch_step; do
            case "$_great_gui_scratch_step" in
                '\(prefix)'*)
                    /bin/stty echo
                    eval "${_great_gui_scratch_step#\(prefix)}"
                    /bin/stty -echo
                    \(marker)
                    ;;
            esac
        done
        """
    }

    var canSubmit: Bool {
        phase == .ready
            && !input.trimmingCharacters(in: .whitespaces).isEmpty
            && input.utf8.count <= Self.inputByteLimit
            && input.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 }
    }

    var selectedScript: String {
        steps.filter(\.included).map(\.command).joined(separator: "\n")
    }

    func attach(id: UUID, send: @escaping (String) -> Void) {
        guard self.id == id, phase == .starting else { return }
        self.send = send
    }

    func shellReady(id: UUID) {
        guard self.id == id, send != nil else { return }
        phase = .ready
    }

    func submit() {
        guard canSubmit, let send else { return }
        let command = input
        input = ""
        steps.append(Step(command: command))
        phase = .running
        // Clear any idle-terminal typing before sending a framed command.
        send("\u{15}" + prefix + command + "\n")
    }

    func include(_ id: Step.ID, _ included: Bool) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].included = included
    }

    func end(id: UUID) {
        guard self.id == id else { return }
        phase = .ended
        send = nil
        input = ""
    }

    func restart() {
        guard phase == .ended else { return }
        id = UUID()
        steps = []
        phase = .starting
    }
}
