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
}

/// Outline projections over a `GraphStore`. The outline is a tree of paths:
/// a node with several incoming edges appears under each parent. A child that
/// is already on its own ancestor path is skipped, so cycles end.
public enum Outline {
  /// The tree under `root`, following outgoing edges of `edgeType`. Nil when
  /// the root node is not stored.
  /// - Throws: any error from the store.
  public static func tree(
    root: ZUID,
    edgeType: String,
    in store: any GraphStore,
  ) async throws -> OutlineItem? {
    guard let node = try await store.getNode(root) else { return nil }
    return try await build(node: node, path: [root], edgeType: edgeType, store: store)
  }

  /// Nodes with no incoming edge of `edgeType`, in ascending zuid order.
  /// - Throws: any error from the store.
  public static func roots(
    edgeType: String,
    in store: any GraphStore,
  ) async throws -> [Node] {
    var result: [Node] = []
    for node in try await store.findNodes(labels: LabelQuery(), limit: nil) {
      let incoming = try await store.edges(from: node.zuid, type: edgeType, direction: .incoming)
      if incoming.isEmpty { result.append(node) }
    }
    return result
  }

  /// The oldest node carrying `label`, or nil. Relies on `findNodes` returning
  /// ascending zuid order.
  /// - Throws: any error from the store.
  public static func homeRoot(label: String, in store: any GraphStore) async throws -> Node? {
    try await store.findNodes(labels: LabelQuery(all: [label]), limit: 1).first
  }

  private static func build(
    node: Node,
    path: [ZUID],
    edgeType: String,
    store: any GraphStore,
  ) async throws -> OutlineItem {
    var kids: [OutlineItem] = []
    for edge in try await store.edges(from: node.zuid, type: edgeType, direction: .outgoing) {
      guard !path.contains(edge.toZUID),
            let child = try await store.getNode(edge.toZUID) else { continue }
      kids.append(try await build(
        node: child,
        path: path + [child.zuid],
        edgeType: edgeType,
        store: store,
      ))
    }
    return OutlineItem(path: path, node: node, children: kids.isEmpty ? nil : kids)
  }
}
