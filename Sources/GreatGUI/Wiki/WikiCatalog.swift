import Foundation

/// The same Markdown catalog is read by the person and by the on-device model.
enum WikiCatalog {
    struct Entry {
        let title: String
        let summary: String
        let category: String
    }

    static func markdown(_ pages: [WikiPage]) -> String {
        let groups = Dictionary(grouping: pages, by: \.kind)
        var sections = ["# Index"]
        for kind in WikiPage.Kind.allCases {
            guard let group = groups[kind] else { continue }
            let sorted = group.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            sections.append("## " + kind.rawValue + "\n\n" + sorted.map { "- [[\($0.title)]] — \($0.summary)" }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    static func entries(_ markdown: String) -> [Entry] {
        var category = ""
        var entries: [Entry] = []
        for line in markdown.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { category = String(line.dropFirst(3)) }
            guard line.hasPrefix("- [["), let link = WikiLinks.inLine(line).first else { continue }
            let rest = line[link.range.upperBound...]
            let summary = rest.hasPrefix(" — ") ? String(rest.dropFirst(3)) : ""
            entries.append(Entry(title: link.target, summary: summary, category: category))
        }
        return entries
    }
}
