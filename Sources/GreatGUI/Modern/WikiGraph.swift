import SwiftUI

/// The most connected page is central. Every other page (including an orphan) is a clickable
/// node. Rings expand with page count so titles and hit targets retain their size.
struct WikiGraph: View {
    let pages: [WikiPage]
    let selection: String?
    let palette: Palette
    let open: (String) -> Void

    private struct Edge: Hashable {
        let first: String
        let second: String
    }

    var body: some View {
        if pages.isEmpty {
            Text("Add a page to see its connections.").foregroundStyle(palette.muted).padding(20)
        } else {
            ScrollView([.horizontal, .vertical]) { diagram.padding(16) }
        }
    }

    private var diagram: some View {
        let titles = Dictionary(uniqueKeysWithValues: pages.map { ($0.title.lowercased(), $0.title) })
        var edges = Set<Edge>()
        for page in pages {
            for target in page.links {
                guard let title = titles[target.lowercased()], title != page.title else { continue }
                edges.insert(Edge(first: min(title, page.title), second: max(title, page.title)))
            }
        }
        var degree: [String: Int] = [:]
        for edge in edges {
            degree[edge.first, default: 0] += 1
            degree[edge.second, default: 0] += 1
        }
        let ordered = pages.sorted {
            let a = degree[$0.title, default: 0], b = degree[$1.title, default: 0]
            return a == b ? $0.title < $1.title : a > b
        }
        var positions = [ordered[0].title: CGPoint.zero]
        var start = 1
        var ring = 0
        while start < ordered.count {
            ring += 1
            let count = min(6 * ring, ordered.count - start)
            for i in 0..<count {
                let angle = 2 * Double.pi * Double(i) / Double(count)
                positions[ordered[start + i].title] = CGPoint(x: cos(angle) * Double(155 * ring),
                                                              y: sin(angle) * Double(82 * ring))
            }
            start += count
        }
        let center = CGPoint(x: CGFloat(155 * ring + 86), y: CGFloat(82 * ring + 32))
        func point(_ name: String) -> CGPoint {
            let p = positions[name] ?? .zero
            return CGPoint(x: p.x + center.x, y: p.y + center.y)
        }
        return ZStack {
            Canvas { context, _ in
                var lines = Path()
                for edge in edges {
                    lines.move(to: point(edge.first))
                    lines.addLine(to: point(edge.second))
                }
                context.stroke(lines, with: .color(palette.muted.opacity(0.55)), lineWidth: 1)
            }
            ForEach(ordered) { page in
                Button { open(page.title) } label: {
                    Text(verbatim: page.title).font(.callout.weight(.medium)).lineLimit(2)
                        .multilineTextAlignment(.center).padding(6).frame(maxWidth: 126)
                        .background(palette.ground).selected(selection == page.title, palette)
                }
                .buttonStyle(.plain).foregroundStyle(palette.accent)
                .accessibilityLabel("\(page.title), \(degree[page.title, default: 0]) connections")
                .help(page.title).position(point(page.title))
            }
        }.frame(width: center.x * 2, height: center.y * 2)
    }
}
