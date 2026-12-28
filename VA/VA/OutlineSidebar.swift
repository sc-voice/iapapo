import SwiftUI
import VACore

/// The sidebar outline, built from the bundled `app-ux-tree.json`. Interim: it
/// reads the graph once when it appears and does not change the detail.
struct OutlineSidebar: View {
  @State private var roots: [OutlineItem] = []

  var body: some View {
    List(roots, children: \.children) { item in
      Text(item.node.name.isEmpty ? "\(item.node.zuid)" : item.node.name)
        .vaStyle(.content)
    }
    .navigationTitle("Outline")
    .task { roots = await OutlineSidebar.load() }
  }

  /// Loads the bundled outline. A missing or undecodable file yields an empty
  /// outline. The file is never written.
  static func load() async -> [OutlineItem] {
    guard let url = Bundle.main.url(forResource: "app-ux-tree", withExtension: "json"),
          let text = try? String(contentsOf: url, encoding: .utf8),
          let tree = try? TreeGraph.fromJSON(text),
          let graph = try? await TreeGraphIngester().ingest(tree) else { return [] }

    let label = UserDefaultsSettings().homeLabel
    let rootNodes: [Node]
    if let home = try? await Outline.homeRoot(label: label, in: graph) {
      rootNodes = [home]
    } else if let oldest = try? await Outline.oldest(in: graph) {
      rootNodes = [oldest]
    } else {
      rootNodes = []
    }

    var items: [OutlineItem] = []
    for node in rootNodes {
      if let tree = try? await Outline.tree(root: node.zuid, edgeTypes: ["contains", "passage", "app-ux-child"], in: graph) {
        items.append(tree)
      }
    }
    return items
  }
}
