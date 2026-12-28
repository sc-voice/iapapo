import Foundation

/// Ingests a `TreeGraph` into an `InMemoryGraph`.
///
/// Every tree node becomes one `Node` — with its supplied ZUID, or a fresh one
/// in document order — and every parent→child link becomes one `Edge` of the
/// parent's resolved `edgeType` — the parent's own, else the nearest ancestor's,
/// else the document-level `edgeType`. Nodes and edges are created in document
/// order, so their zuids sort in that order too. The graph is built through
/// `apply(_:)`, so a failure anywhere discards the whole batch.
public struct TreeGraphIngester: Sendable {
  public init() {}

  /// - Parameter tree: the parsed tree. The edge type comes from the tree's
  ///   per-node resolved `edgeType`, not the document-level default directly.
  /// - Returns: a new `InMemoryGraph` holding the tree's nodes and edges.
  /// - Throws: any error from the graph store.
  public func ingest(_ tree: TreeGraph) async throws -> InMemoryGraph {
    var writes: [GraphWrite] = []
    build(node: tree.root, parentZuid: nil, parentEdgeType: nil, writes: &writes)
    let graph = InMemoryGraph()
    try await graph.apply(writes)
    return graph
  }

  /// Creates one node for `node` and, when it has a parent, one edge from the
  /// parent to the node. The edge type is the parent's resolved `edgeType`.
  /// Child nodes and edges follow the parent's, keeping document order.
  private func build(
    node: TreeNode,
    parentZuid: ZUID?,
    parentEdgeType: String?,
    writes: inout [GraphWrite],
  ) {
    let zuid = node.zuid ?? ZUID.create()
    writes.append(.createNode(Node(
      zuid: zuid,
      labels: node.labels,
      name: node.name,
      summary: node.summary,
      lemmas: node.lemmas,
      data: node.data,
    )))
    if let parentZuid, let parentEdgeType {
      writes.append(.createEdge(Edge(
        zuid: ZUID.create(),
        type: parentEdgeType,
        fromZUID: parentZuid,
        toZUID: zuid,
      )))
    }
    for child in node.children {
      build(node: child, parentZuid: zuid, parentEdgeType: node.edgeType, writes: &writes)
    }
  }
}
