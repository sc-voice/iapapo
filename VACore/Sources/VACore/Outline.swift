import Foundation

/// One row of an outline. `path` is the chain of zuids from the root to this
/// node, so a node that appears under several parents has a distinct identity
/// in each place. `children` is nil for a leaf, which `List(children:)` needs
/// to omit the disclosure triangle.
public struct OutlineItem: Identifiable, Equatable, Sendable {
  public let path: [ZUID]
  public let node: Node
  public var children: [OutlineItem]?

  public var id: [ZUID] { path }

  public init(path: [ZUID], node: Node, children: [OutlineItem]? = nil) {
    self.path = path
    self.node = node
    self.children = children
  }
}

/// Outline projections over a `Graph`. The outline is a tree of paths:
/// a node with several incoming edges appears under each parent. A child that
/// is already on its own ancestor path is skipped, so cycles end.
public enum Outline {
  /// The tree under `root`, following outgoing edges whose type is in `edgeTypes`. Nil when
  /// the root node is not stored.
  /// - Throws: any error from the store.
  public static func tree(
    root: ZUID,
    edgeTypes: Set<String>,
    in store: any Graph,
  ) async throws -> OutlineItem? {
    guard let node = try await store.getNode(root) else { return nil }
    return try await build(node: node, path: [root], edgeTypes: edgeTypes, store: store)
  }

  /// The oldest node (lowest zuid), or nil for an empty graph. Any node can
  /// root a tree; `tree(root:)` stops at cycles.
  /// - Throws: any error from the store.
  public static func oldest(in store: any Graph) async throws -> Node? {
    let everything = try PredicateGraph(GraphSnapshot(
      zuid: ZUID.create(),
      nodes: [Node(zuid: ZUID.create(), labels: ["Predicate.true"], summary: "", lemmas: "", data: [:])],
      edges: [],
    ))
    return try await store.findNodes(filter: everything, options: FindNodesOptions(limit: 1)).first
  }

  /// The oldest node carrying `label`, or nil. `findNodes` returns ascending zuid order.
  /// - Throws: any error from the store.
  public static func homeRoot(label: String, in store: any Graph) async throws -> Node? {
    let labelled = try PredicateGraph(GraphSnapshot(
      zuid: ZUID.create(),
      nodes: [Node(
        zuid: ZUID.create(),
        labels: ["Predicate.compare"],
        summary: "",
        lemmas: "",
        data: ["field": .string("labels"), "op": .string("contains"), "value": .string(label)],
      )],
      edges: [],
    ))
    return try await store.findNodes(filter: labelled, options: FindNodesOptions(limit: 1)).first
  }

  private static func build(
    node: Node,
    path: [ZUID],
    edgeTypes: Set<String>,
    store: any Graph,
  ) async throws -> OutlineItem {
    var kids: [OutlineItem] = []
    for edge in try await store.edges(from: node.zuid, type: nil, direction: .outgoing)
      where edgeTypes.contains(edge.type) {
      guard !path.contains(edge.toZUID),
            let child = try await store.getNode(edge.toZUID) else { continue }
      kids.append(try await build(
        node: child,
        path: path + [child.zuid],
        edgeTypes: edgeTypes,
        store: store,
      ))
    }
    return OutlineItem(path: path, node: node, children: kids.isEmpty ? nil : kids)
  }
}
