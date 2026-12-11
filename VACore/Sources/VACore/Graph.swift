import Foundation

// Graph.swift is an in-memory implementation of the GraphStore protocol.
// Graph.swift can be used by itself for in-memory graph models.
// It can also be extended to facilitate GraphStore implementation for durable stores.

/// Every node and edge of an `InMemoryGraph`, for persistence.
public struct GraphJSON: Codable, Equatable, Sendable {
  public let nodes: [Node]
  public let edges: [Edge]

  public init(nodes: [Node], edges: [Edge]) {
    self.nodes = nodes
    self.edges = edges
  }

  /// Captures every node and edge of `graph`, in zuid order.
  public static func fromGraph(_ graph: InMemoryGraph) async -> GraphJSON {
    let (nodes, edges) = await graph.contents()
    return GraphJSON(
      nodes: nodes.sorted { $0.zuid < $1.zuid },
      edges: edges.sorted { $0.zuid < $1.zuid },
    )
  }

  /// Byte-stable text form, indented with two spaces, without escaped slashes.
  /// Nodes and edges are sorted by zuid, labels by `Node.encode`, and object
  /// keys by the encoder. Equal graphs give equal text, whatever order they
  /// were built in.
  /// - Throws: `EncodingError` if a value cannot be encoded, such as a
  ///   non-finite number.
  public func toString() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let compact = try encoder.encode(GraphJSON(
      nodes: nodes.sorted { $0.zuid < $1.zuid },
      edges: edges.sorted { $0.zuid < $1.zuid },
    ))
    return Self.indented(String(decoding: compact, as: UTF8.self))
  }

  /// Parses JSON text in the shape `toString()` writes.
  /// - Throws: `DecodingError` if the text is not a valid `GraphJSON`.
  public static func fromString(_ text: String) throws -> GraphJSON {
    try JSONDecoder().decode(GraphJSON.self, from: Data(text.utf8))
  }

  /// Re-indents compact JSON from `JSONEncoder`. String contents are copied
  /// verbatim, and empty objects and arrays stay on one line.
  private static func indented(_ compact: String) -> String {
    func newline(_ depth: Int) -> String {
      "\n" + String(repeating: "  ", count: depth)
    }
    let chars = Array(compact)
    var out = ""
    var depth = 0
    var inString = false
    var escaped = false
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if inString {
        out.append(c)
        if escaped {
          escaped = false
        } else if c == "\\" {
          escaped = true
        } else if c == "\"" {
          inString = false
        }
      } else {
        switch c {
        case "\"":
          inString = true
          out.append(c)
        case "{", "[":
          let close: Character = c == "{" ? "}" : "]"
          out.append(c)
          if i + 1 < chars.count, chars[i + 1] == close {
            out.append(close)
            i += 1
          } else {
            depth += 1
            out += newline(depth)
          }
        case "}", "]":
          depth -= 1
          out += newline(depth)
          out.append(c)
        case ",":
          out.append(c)
          out += newline(depth)
        case ":":
          out += ": "
        default:
          out.append(c)
        }
      }
      i += 1
    }
    return out
  }

  /// Builds a new graph holding these nodes and edges.
  /// - Parameter protectedEdgeTypes: Not stored in the JSON, so pass it here.
  /// - Throws: the error of the first invalid write, such as a dangling edge.
  public func toGraph(
    protectedEdgeTypes: Set<String> = InMemoryGraph.defaultProtectedEdgeTypes,
  ) async throws -> InMemoryGraph {
    let graph = InMemoryGraph(protectedEdgeTypes: protectedEdgeTypes)
    let writes: [GraphWrite] = nodes.map { .createNode($0) } +
      edges.map { .createEdge($0) }
    try await graph.apply(writes)
    return graph
  }
}

/// Label order is fixed here, because `labels` is a `Set` with no stable order.
/// Object key order is fixed by the encoder: use `GraphJSON.toString()`.
///
/// This encoder is hand-written and lists every property by name. When `Node`
/// gains a property, add it here too, or it is silently dropped from JSON.
extension Node {
  private enum JSONKeys: String, CodingKey {
    case zuid, labels, name, summary, lemmas, data
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: JSONKeys.self)
    try container.encode(zuid, forKey: .zuid)
    try container.encode(labels.sorted(), forKey: .labels)
    try container.encode(name, forKey: .name)
    try container.encode(summary, forKey: .summary)
    try container.encode(lemmas, forKey: .lemmas)
    try container.encode(data, forKey: .data)
  }

  /// Decodes a node. A missing `data` key decodes as an empty map, so a sparse
  /// node is valid input. `encode` always writes `data`.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: JSONKeys.self)
    self.init(
      zuid: try container.decode(ZUID.self, forKey: .zuid),
      labels: Set(try container.decode([String].self, forKey: .labels)),
      name: try container.decode(String.self, forKey: .name),
      summary: try container.decode(String.self, forKey: .summary),
      lemmas: try container.decode(String.self, forKey: .lemmas),
      data: try container.decodeIfPresent([String: JSONValue].self, forKey: .data) ?? [:],
    )
  }
}

/// Errors thrown by `InMemoryGraph`.
public enum GraphError: Error, Equatable {
  case nodeExists(ZUID)
  case nodeNotFound(ZUID)
  case edgeExists(ZUID)
  case edgeNotFound(ZUID)
  /// An edge endpoint names no stored node. Unknown endpoints (sentinel
  /// nodes) are deferred; see the doc's Endpoint states section.
  case endpointNotFound(ZUID)
  /// The node has incoming protected edges, so deleting it would dangle them.
  case deleteRefused(ZUID)
}

/// Reference in-memory implementation of `GraphStore`, for tests and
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
public actor InMemoryGraph: GraphStore {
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

  /// Nodes matching the label filter, in zuid order, up to `limit`.
  public func findNodes(labels: LabelQuery, limit: Int?) -> [Node] {
    let found = nodes.values
      .filter { matches($0, labels) }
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
  fileprivate func contents() -> (nodes: [Node], edges: [Edge]) {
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
