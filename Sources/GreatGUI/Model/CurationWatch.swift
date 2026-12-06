import Foundation
import Observation

/// Reminders are local to this Mac. Only repositories explicitly selected for watching are polled.
@MainActor @Observable
final class CurationWatch {
    private struct Project: Codable, Equatable {
        let folder: String
        var reviewedHead: String?
    }

    struct Status: Equatable {
        let head: String
        let files: Set<String>
        var drafts: Int { files.count }
    }

    private let preferences: UserDefaults
    private let key = "repositoryCurationWatches"
    private var projects: [String: Project]
    private(set) var status: [String: Status] = [:]
    @ObservationIgnored private var interval: Duration?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(preferences: UserDefaults) {
        self.preferences = preferences
        projects = preferences.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Project].self, from: $0) } ?? [:]
    }

    deinit { task?.cancel() }

    func start(every interval: Duration = .seconds(30)) {
        self.interval = interval
        restart()
    }

    func migrateRegistrations(from old: String, to workspace: String) {
        let oldDirectory = URL(fileURLWithPath: old).appending(path: "repos").standardizedFileURL
        var migrated = false
        for (id, project) in projects {
            let file = URL(fileURLWithPath: id)
            guard file.deletingLastPathComponent().standardizedFileURL.path == oldDirectory.path else { continue }
            let target = URL(fileURLWithPath: workspace).appending(path: "repos/" + file.lastPathComponent).path
            if projects[target] == nil { projects[target] = project }
            projects[id] = nil
            status[id] = nil
            migrated = true
        }
        if migrated { save(); restart() }
    }

    func isWatching(_ id: String) -> Bool { projects[id] != nil }

    func stopIfMoved(_ id: String, to folder: String) {
        if let project = projects[id], project.folder != folder { set(id, folder: nil) }
    }

    func set(_ id: String, folder: String?) {
        projects[id] = folder.map { Project(folder: $0) }
        status[id] = nil
        save()
        restart()
    }

    func changedHead(_ id: String) -> String? {
        guard let head = status[id]?.head, !head.isEmpty,
              let reviewed = projects[id]?.reviewedHead, reviewed != head else { return nil }
        return head
    }

    func needsReview(_ id: String) -> Bool { (status[id]?.drafts ?? 0) > 0 || changedHead(id) != nil }
    var pendingCount: Int { status.keys.filter { needsReview($0) }.count }

    func markReviewed(_ id: String) {
        guard let head = status[id]?.head else { return }
        projects[id]?.reviewedHead = head
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(projects) { preferences.set(data, forKey: key) }
    }

    private func restart() {
        task?.cancel()
        guard let interval, !projects.isEmpty else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.scan()
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    func scan() async {
        for (id, project) in projects {
            guard !Task.isCancelled else { return }
            let observed = await Task.detached(priority: .utility) { Self.read(project.folder, registration: id) }.value
            guard !Task.isCancelled, projects[id] == project else { continue }
            if let observed, project.reviewedHead == nil {
                projects[id]?.reviewedHead = observed.head
                save()
            }
            if status[id] != observed { status[id] = observed }
        }
    }

    private nonisolated static func read(_ path: String, registration: String) -> Status? {
        let files = FileManager.default
        let folder = URL(fileURLWithPath: path)
        guard files.fileExists(atPath: registration), files.fileExists(atPath: folder.appending(path: ".git").path) else { return nil }
        let commit = UpdateCheck.git(["rev-parse", "--verify", "--quiet", "HEAD"], in: folder, timeout: 5)
        guard commit.status == 0 || commit.status == 1 else { return nil }
        let directory = folder.appending(path: ".ds/captures")
        var drafts = Set<String>()
        if files.fileExists(atPath: directory.path) {
            guard directory.resolvingSymlinksInPath().standardizedFileURL.path ==
                    folder.resolvingSymlinksInPath().appending(path: ".ds/captures").standardizedFileURL.path,
                  let entries = try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                               options: [.skipsHiddenFiles]) else { return nil }
            for url in entries {
                guard url.pathExtension == "md", let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      info.isRegularFile == true, info.isSymbolicLink != true else { continue }
                drafts.insert(url.lastPathComponent)
            }
        }
        return Status(head: commit.output.trimmingCharacters(in: .whitespacesAndNewlines), files: drafts)
    }
}
