import SwiftUI
import VACore

/// The sidebar outline, built from the bundled `app-ux-tree.json`. Interim: it
/// reads the graph once when it appears and does not change the detail.
/// The Home node is a wrapper only — it is never shown, its children are.
/// Failures are logged and surfaced in the sidebar instead of vanishing into
/// an empty list.
struct OutlineSidebar: View {
  @State private var roots: [OutlineItem] = []
  @State private var failureMessage: String?

  var body: some View {
    List(roots, children: \.children) { item in
      Text(item.node.name.isEmpty ? "\(item.node.zuid)" : item.node.name)
        .vaStyle(.content)
    }
    .navigationTitle("Outline")
    .task { await load() }
    .overlay {
      if roots.isEmpty {
        if let failureMessage {
          VStack(alignment: .center, spacing: 6) {
            Text("Outline unavailable")
              .vaStyle(.heading)
            Text(failureMessage)
              .vaStyle(.note)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          .padding()
        } else {
          Text("No outline")
            .vaStyle(.content)
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  /// Loads the bundled outline. Any failure is logged and shown in the sidebar
  /// instead of returning an empty list silently. The file is never written.
  private func load() async {
    roots = []
    failureMessage = nil

    guard let url = Bundle.main.url(forResource: "app-ux-tree", withExtension: "json") else {
      fail("app-ux-tree.json is missing from the app bundle",
           user: "The outline file is missing from the app bundle.")
      return
    }

    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      fail("app-ux-tree.json could not be read from \(url.path)",
           user: "The outline file could not be read.")
      return
    }

    let tree: RootedTree
    do {
      tree = try RootedTree.fromJSON(text)
    } catch {
      fail("app-ux-tree.json is not a valid RootedTree: \(error)",
           user: "The outline file is not valid — it could not be parsed.")
      return
    }

    let graph: InMemoryGraph
    do {
      graph = try await tree.toGraph()
    } catch {
      fail("outline graph ingest failed: \(error)",
           user: "The outline file could not be ingested.")
      return
    }

    let label = UserDefaultsSettings().homeLabel
    let rootNodes: [(node: Node, isHome: Bool)]
    do {
      if let home = try await Outline.homeRoot(label: label, in: graph) {
        rootNodes = [(home, true)]
      } else if let oldest = try await Outline.oldest(in: graph) {
        rootNodes = [(oldest, false)]
      } else {
        rootNodes = []
      }
    } catch {
      fail("outline root lookup failed: \(error)",
           user: "The outline could not be read.")
      return
    }

    var items: [OutlineItem] = []
    for root in rootNodes {
      do {
        if let outlineTree = try await Outline.tree(
          root: root.node.zuid,
          edgeTypes: ["contains", "passage", "app-ux-child"],
          in: graph
        ) {
          if root.isHome {
            // The home wrapper is never shown: its children are the top rows.
            items.append(contentsOf: outlineTree.children ?? [])
          } else {
            items.append(outlineTree)
          }
        }
      } catch {
        VALogger.log.error("outline: tree for \(root.node.zuid) failed: \(error)")
        failureMessage = "The outline could not be displayed."
      }
    }

    roots = items
    if items.isEmpty && failureMessage == nil {
      VALogger.log.notice("outline: graph loaded but produced no roots")
    } else {
      VALogger.log.info("outline: loaded \(items.count) root(s)")
    }
  }

  /// Records a failure: logs the detail and shows the user a short message.
  private func fail(_ detail: String, user: String) {
    VALogger.log.error("outline: \(detail)")
    roots = []
    failureMessage = user
  }
}
