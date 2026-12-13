import Foundation

// In-memory implementation of the `Graph` protocol (Graph.swift).
// Reference store for tests, prototypes, and graph templates for merging.

/// Reference in-memory implementation of `Graph`, for tests and
/// prototypes. It carries the shared graph rules, so any other store should
/// match its behavior. Storage is the only part a real backend replaces.
///
/// Rules enforced here (doc/07XHfd-Application-Graph-Model.md):
/// - `zuid` is the identity.
/// - Edges require both endpoints to be stored nodes.
/// - `deleteNode` returns the before-image, never deletes edges, and refuses
///   when an incoming edge has a protected type (`Proxy`, derived-from).
/// - `apply` is all-or-nothing.
/// - Results are ordered by `zuid` (chronological).
///
/// The protected edge types are an assumption: the doc names the rule but not
/// the type strings. Pass `protectedEdgeTypes` to change them.
public actor InMemoryGraph: Graph {
  /// Default edge types that block deleting their target node.
  public static let defaultProtectedEdgeTypes: Set<String> = ["Proxy", "derivedFrom"]

  private var nodes: [ZUID: Node] = [:]
  private var edgeStore: [ZUID: Edge] = [:]
  private let protectedEdgeTypes: Set<String>

  /// - Parameter protectedEdgeTypes: Edge types that block deleting their
  ///   target node. Defaults to `defaultProtectedEdgeTypes`.
  public init(protectedEdgeTypes: Set<String> = InMemoryGraph.defaultProtectedEdgeTypes) {
    self.protectedEdgeTypes = protectedEdgeTypes
  }

  // MARK: - Nodes

  /// Stores a new node.
  /// - Throws: `GraphError.nodeExists` if the zuid is already stored.
  public func createNode(_ node: Node) throws -> Node {
    guard nodes[node.zuid] == nil else { throw GraphError.nodeExists(node.zuid) }
    nodes[node.zuid] = node
    return node
  }

  public func getNode(_ zuid: ZUID) -> Node? {
    nodes[zuid]
  }

  /// Replaces a stored node's fields.
  /// - Throws: `GraphError.nodeNotFound`.
  public func updateNode(_ node: Node) throws -> Node {
    guard nodes[node.zuid] != nil else {
      throw GraphError.nodeNotFound(node.zuid)
    }
    nodes[node.zuid] = node
    return node
  }

  /// Deletes a node and returns its before-image. Edges are kept.
  /// - Throws: `GraphError.nodeNotFound`, or `GraphError.deleteRefused` when a
  ///   protected edge points at the node.
  public func deleteNode(_ zuid: ZUID) throws -> Node {
    guard let node = nodes[zuid] else { throw GraphError.nodeNotFound(zuid) }
    let blocked = edgeStore.values.contains {
      $0.toZUID == zuid && protectedEdgeTypes.contains($0.type)
    }
    guard !blocked else { throw GraphError.deleteRefused(zuid) }
    nodes[zuid] = nil
    return node
  }

  // MARK: - Edges

  /// Stores a new edge. Both endpoints must be stored nodes.
  /// - Throws: `GraphError.edgeExists`, or `GraphError.endpointNotFound`.
  public func createEdge(_ edge: Edge) throws -> Edge {
    guard edgeStore[edge.zuid] == nil else { throw GraphError.edgeExists(edge.zuid) }
    try requireEndpoints(edge)
    edgeStore[edge.zuid] = edge
    return edge
  }

  /// Replaces a stored edge. Endpoints may change, for example when an unknown
  /// endpoint becomes known.
  /// - Throws: `GraphError.edgeNotFound`, or `GraphError.endpointNotFound`.
  public func updateEdge(_ edge: Edge) throws -> Edge {
    guard edgeStore[edge.zuid] != nil else { throw GraphError.edgeNotFound(edge.zuid) }
    try requireEndpoints(edge)
    edgeStore[edge.zuid] = edge
    return edge
  }

  public func getEdge(_ zuid: ZUID) -> Edge? {
    edgeStore[zuid]
  }

  /// Deletes an edge and returns its before-image.
  /// - Throws: `GraphError.edgeNotFound`.
  public func deleteEdge(_ zuid: ZUID) throws -> Edge {
    guard let edge = edgeStore[zuid] else { throw GraphError.edgeNotFound(zuid) }
    edgeStore[zuid] = nil
    return edge
  }

  // MARK: - Traversal and query

  /// Edges touching `zuid`, filtered by type, in zuid order.
  /// `outgoing` matches `fromZUID`, `incoming` matches `toZUID`, and
  /// `undirected` matches either.
  public func edges(
    from zuid: ZUID,
    type: String?,
    direction: Direction,
  ) -> [Edge] {
    edgeStore.values
      .filter { edge in
        guard type == nil || edge.type == type else { return false }
        switch direction {
        case .outgoing: return edge.fromZUID == zuid
        case .incoming: return edge.toZUID == zuid
        case .undirected: return edge.fromZUID == zuid || edge.toZUID == zuid
        }
      }
      .sorted { $0.zuid < $1.zuid }
  }

  /// Counts edges whose `toZUID` is `zuid`, optionally filtered by type.
  public func countEdges(to zuid: ZUID, type: String?) -> Int {
    edgeStore.values.filter { edge in
      edge.toZUID == zuid && (type == nil || edge.type == type)
    }.count
  }

  /// Nodes that meet `filter`, in ascending zuid order, up to `options.limit`.
  /// - Throws: `FindNodesError.negativeLimit` if the limit is negative.
  public func findNodes(filter: any NodeFilter, options: FindNodesOptions?) throws -> [Node] {
    let limit = options?.limit
    if let limit, limit < 0 { throw FindNodesError.negativeLimit(limit) }
    let found = nodes.values
      .filter { filter.matchesNode(dataNode: $0) }
      .sorted { $0.zuid < $1.zuid }
    return limit.map { Array(found.prefix($0)) } ?? found
  }

  /// Nodes whose `lemmas` contain every whitespace-separated token of `query`,
  /// in zuid order, up to `limit`. Matching is exact on whole tokens. The
  /// caller lemmatizes both the stored lemmas and the query, so this store does
  /// not rank. See doc 07XKsd (Graph Search with Lemmas).
  public func fullTextSearch(
    _ query: String,
    labels: LabelQuery,
    limit: Int,
  ) -> [Node] {
    let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
    let found = nodes.values
      .filter { node in
        matches(node, labels) && tokens.allSatisfy { token in
          Self.padded(node.lemmas).contains(Self.padded(token))
        }
      }
      .sorted { $0.zuid < $1.zuid }
    return Array(found.prefix(limit))
  }

  // MARK: - Batch

  /// Applies writes in order. If any write fails, none are kept.
  /// - Throws: the error of the first failing write.
  public func apply(_ batch: [GraphWrite]) throws {
    let savedNodes = nodes
    let savedEdges = edgeStore
    do {
      for write in batch {
        switch write {
        case let .createNode(node): _ = try createNode(node)
        case let .updateNode(node): _ = try updateNode(node)
        case let .createEdge(edge): _ = try createEdge(edge)
        case let .updateEdge(edge): _ = try updateEdge(edge)
        case let .deleteEdge(zuid): _ = try deleteEdge(zuid)
        }
      }
    } catch {
      nodes = savedNodes
      edgeStore = savedEdges
      throw error
    }
  }

  // MARK: - Helpers

  /// Every node and edge, read in one actor call so the pair is consistent.
  func contents() -> (nodes: [Node], edges: [Edge]) {
    (Array(nodes.values), Array(edgeStore.values))
  }

  private func requireEndpoints(_ edge: Edge) throws {
    guard nodes[edge.fromZUID] != nil else {
      throw GraphError.endpointNotFound(edge.fromZUID)
    }
    guard nodes[edge.toZUID] != nil else {
      throw GraphError.endpointNotFound(edge.toZUID)
    }
  }

  private func matches(_ node: Node, _ query: LabelQuery) -> Bool {
    query.all.isSubset(of: node.labels) && node.labels.isDisjoint(with: query.none)
  }

  /// Wraps text in spaces so whole-token matching works on space-padded lemmas.
  private static func padded(_ text: String) -> String {
    " " + text.split(whereSeparator: \.isWhitespace).joined(separator: " ") + " "
  }
}
