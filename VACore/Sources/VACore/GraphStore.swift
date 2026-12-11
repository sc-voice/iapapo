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
/// - `data` — a JSON-compatible map for everything else (e.g. `name`,
///   `contentRef`, `contentHash`, `stale`). The store does not interpret it.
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

/// The GraphStore is the abstract interface for all graph operations.
///
/// The app works exclusively against the protocol; the engine is pluggable
/// (SQLite first, Relate later). No implementation exists yet — this file
/// declares the contract.
public protocol GraphStore {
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
  func findNodes(labels: LabelQuery, limit: Int?) async throws -> [Node]
  func fullTextSearch(
    _ query: String,
    labels: LabelQuery,
    limit: Int,
  ) async throws -> [Node]

  // Batch: all writes succeed or none do
  func apply(_ batch: [GraphWrite]) async throws
}
