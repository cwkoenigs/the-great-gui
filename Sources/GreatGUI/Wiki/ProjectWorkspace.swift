import Foundation

/// Only repo and project tools receive this environment. A normal terminal keeps its own settings.
struct ProjectWorkspace: Sendable {
    let root: URL
    init(wikiRoot: URL = WikiVault.defaultRoot) { root = wikiRoot.appending(path: "Projects", directoryHint: .isDirectory) }

    func environment() -> [String: String] {
        var values = DocsBuild.toolEnvironment()
        if values["DS_WIKI_IMPORT"] == nil, let old = values["DS_CANON"], old != root.path { values["DS_WIKI_IMPORT"] = old }
        values["DS_PROJECT_WORKSPACE"] = root.path
        // Older engines must fail at the new location instead of writing into the old checkout.
        values["DS_CANON"] = root.path
        values["DS_CANON_PULL"] = "0"
        return values
    }
}
