import CryptoKit
import Foundation

/// A node in the graph model
/// (doc/07XHfd-Application-Graph-Model.md).
///
/// - `zuid` — the identity. Immutable, globally unique, self-ordering
///   (chronological). The only thing that identifies a node.
/// - `labels` — the roles the node plays (e.g. `["Markdown"]`). Zero or more
///   per node, shared across nodes, never unique. `Unknown` is reserved for
///   the sentinel endpoint and never set by the application.
/// - `name` — the display name. May be blank. Separate from `data`, which
///   belongs to the artifact.
/// - `summary` — a short, human-readable summary of the node. Stored in its
///   own column; the store does not interpret it.
/// - `lemmas` — the space-padded lemma stream the search matches against.
///   Derived data, written by the caller; the store never lemmatizes.
/// - `data` — a JSON-compatible map for everything else (e.g. `city`,
///   `telephone`, `age``). The store does not interpret it.
public struct Node: Codable, Equatable, Sendable {
  public let zuid: ZUID
  public let labels: Set<String>
  public let name: String
  public let summary: String
  public let lemmas: String
  public let data: [String: JSONValue]

  public init(
    zuid: ZUID,
    labels: Set<String>,
    name: String = "",
    summary: String,
    lemmas: String,
    data: [String: JSONValue],
  ) {
    self.zuid = zuid
    self.labels = labels
    self.name = name
    self.summary = summary
    self.lemmas = lemmas
    self.data = data
  }

  /// The slug this node would get from its zuid and text: the first 6
  /// characters of the zuid text, then up to the first four words of the text
  /// as lowercase ASCII joined by hyphens, capped at 64 characters. The text is
  /// `name`, or `summary` when the name is blank. Diacritics are folded first.
  /// If both are blank, the result is the prefix alone. The result is a
  /// candidate, derived on demand — the store never stores it.
  public func createSlug() -> String {
    let prefix = String(zuid.text.prefix(6))
    let source = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? summary
      : name
    let folded = source.folding(options: .diacriticInsensitive, locale: nil)
    var words: [String] = []
    var word = ""
    for character in folded.lowercased() {
      if character.isASCII, character.isLetter || character.isNumber {
        word.append(character)
      } else if !word.isEmpty {
        words.append(word)
        word = ""
      }
    }
    if !word.isEmpty {
      words.append(word)
    }
    var title = String(words.prefix(4).joined(separator: "-").prefix(64))
    while title.hasSuffix("-") {
      title.removeLast()
    }
    return title.isEmpty ? prefix : "\(prefix)-\(title)"
  }
}

/// An edge between two nodes.
public struct Edge: Codable, Equatable, Sendable {
  /// The identity of the edge.
  public let zuid: ZUID
  /// The semantic role of the connection (e.g. `main_project`, `REFERENCES`).
  public let type: String
  /// The source node.
  public let fromZUID: ZUID
  /// The target node.
  public let toZUID: ZUID
  /// Optional connection metadata.
  public let data: [String: JSONValue]?

  public init(
    zuid: ZUID,
    type: String,
    fromZUID: ZUID,
    toZUID: ZUID,
    data: [String: JSONValue]? = nil,
  ) {
    self.zuid = zuid
    self.type = type
    self.fromZUID = fromZUID
    self.toZUID = toZUID
    self.data = data
  }
}

/// The direction of a traversal.
public enum Direction: Sendable {
  case outgoing
  case incoming
  case undirected
}

/// A label filter for node queries.
///
/// - `all`: the node must carry every label in this set.
/// - `none`: the node must carry none of the labels in this set.
public struct LabelQuery: Codable, Equatable, Sendable {
  public let all: Set<String>
  public let none: Set<String>

  public init(all: Set<String> = [], none: Set<String> = []) {
    self.all = all
    self.none = none
  }
}

/// A write in an atomic batch. `apply` is all-or-nothing.
public enum GraphWrite: Sendable {
  case createNode(Node)
  case updateNode(Node)
  case createEdge(Edge)
  case updateEdge(Edge)
  case deleteEdge(ZUID)
}


/// JSON persistance wrapper
///
/// `signature` is stored for serialization only. The client that writes the
/// snapshot sets it, and it may use its own method. It is not the verification
/// source: `getSignature()` computes the default signature on demand.
public struct GraphSnapshot: Codable, Equatable, Sendable {
  /// Identifies this capture. Two captures of the same graph have different
  /// `zuid`s. It is not part of the content that `getSignature()` hashes.
  public let zuid: ZUID
  public let nodes: [Node]
  public let edges: [Edge]
  /// Client-set signature, omitted from JSON when `nil`.
  public let signature: String?

  public init(
    zuid: ZUID,
    nodes: [Node],
    edges: [Edge],
    signature: String? = nil,
  ) {
    self.zuid = zuid
    self.nodes = nodes
    self.edges = edges
    self.signature = signature
  }

  /// Captures every node and edge of `graph`, in zuid order, under a new `zuid`.
  public static func fromGraph(_ graph: InMemoryGraph) async -> GraphSnapshot {
    let (nodes, edges) = await graph.contents()
    return GraphSnapshot(
      zuid: ZUID.create(),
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
    let compact = try encoder.encode(GraphSnapshot(
      zuid: zuid,
      nodes: nodes.sorted { $0.zuid < $1.zuid },
      edges: edges.sorted { $0.zuid < $1.zuid },
      signature: signature,
    ))
    return Self.indented(String(decoding: compact, as: UTF8.self))
  }

  /// The default signature: SHA-256 of the sorted nodes and edges, as lowercase
  /// hex. It ignores `zuid` and the stored `signature`, so it depends only on
  /// the content. Pure: nothing is stored.
  /// - Throws: `EncodingError`, as `toString()` does.
  public func getSignature() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let content = Content(
      nodes: nodes.sorted { $0.zuid < $1.zuid },
      edges: edges.sorted { $0.zuid < $1.zuid },
    )
    let text = Self.indented(String(decoding: try encoder.encode(content), as: UTF8.self))
    let digest = SHA256.hash(data: Data(text.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  /// The content hashed by `getSignature()`: nodes and edges only.
  private struct Content: Encodable {
    let nodes: [Node]
    let edges: [Edge]
  }

  /// Parses JSON text in the shape `toString()` writes.
  /// - Throws: `DecodingError` if the text is not a valid `GraphSnapshot`.
  public static func fromString(_ text: String) throws -> GraphSnapshot {
    try JSONDecoder().decode(GraphSnapshot.self, from: Data(text.utf8))
  }

  /// Re-indents compact JSON from `JSONEncoder`. String contents are copied
  /// verbatim, and empty objects and arrays stay on one line. Shared with
  /// `RootedTree`, which emits the same canonical form.
  static func indented(_ compact: String) -> String {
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
/// Object key order is fixed by the encoder: use `GraphSnapshot.toString()`.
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

/// Errors thrown by a `Graph`.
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

/// The mutable graph: the abstract interface for all graph operations.
///
/// The app works exclusively against the protocol; the engine is pluggable
/// (`InMemoryGraph` for tests and templates; SQLite and Relate later). This
/// file declares the contract.
public protocol Graph {
  // Node Operations
  func createNode(_ node: Node) async throws -> Node
  func getNode(_ zuid: ZUID) async throws -> Node?
  func updateNode(_ node: Node) async throws -> Node
  /// Deletes the node and returns the before-image. Edges are not deleted
  /// with the node.
  func deleteNode(_ zuid: ZUID) async throws -> Node

  // Edge Operations
  func createEdge(_ edge: Edge) async throws -> Edge
  /// Updates an edge (e.g. when an unknown endpoint becomes known).
  func updateEdge(_ edge: Edge) async throws -> Edge
  func getEdge(_ zuid: ZUID) async throws -> Edge?
  /// Deletes the edge and returns the before-image.
  func deleteEdge(_ zuid: ZUID) async throws -> Edge

  // Traversal & Query
  func edges(
    from zuid: ZUID,
    type: String?,
    direction: Direction,
  ) async throws -> [Edge]
  func countEdges(to zuid: ZUID, type: String?) async throws -> Int
  /// Nodes that meet `filter`, in ascending zuid order, up to `options.limit`.
  func findNodes(filter: any NodeFilter, options: FindNodesOptions?) async throws -> [Node]
  func fullTextSearch(
    _ query: String,
    labels: LabelQuery,
    limit: Int,
  ) async throws -> [Node]

  // Batch: all writes succeed or none do
  func apply(_ batch: [GraphWrite]) async throws
}

/// A durable graph store. Extend this protocol to add functionality such as
/// cipher support. It is empty for now; `Graph` holds the operations.
public protocol GraphStore: Graph {}
