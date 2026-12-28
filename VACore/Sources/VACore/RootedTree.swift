import Foundation
import JSONSchema

/// Errors thrown by `RootedTree.fromJSON` and `RootedTree.toJSON`.
public enum RootedTreeError: Error, Equatable {
  /// The JSON could not be parsed.
  case malformedJSON(String)
  /// The `type` field is missing or is not the RootedTree schema URI.
  case unsupportedType(String)
  /// `edgeType` is missing, empty, or not a string.
  case invalidEdgeType(String)
  /// `root` is missing or is not an object.
  case missingRoot
  /// An object carries a key it does not declare.
  case unknownKey(String, path: String)
  /// A node has no labels, or has an empty or non-string one.
  case invalidLabels(path: String)
  /// A node's `children` is not an array, or a child is not an object.
  case invalidChildren(path: String)
  /// A node's `data` is not an object.
  case invalidData(path: String)
  /// A node's `zuid` is not a valid ZUID.
  case invalidZUID(path: String)
  /// An optional string field is present but not a string.
  case invalidField(String, path: String)
  /// An object cannot be encoded.
  case encodingFailed
  /// The document failed validation against the embedded RootedTree schema.
  case schemaValidationFailed(String)
}

/// One node of a RootedTree document. An implementation detail of `RootedTree`:
/// not part of the public API. Held internally by `RootedTree` so the public
/// surface stays `fromJSON` / `toJSON` / `edgeType`.
struct RootedTreeNode: Equatable, Sendable {
  var zuid: ZUID?
  var labels: Set<String>
  var name: String
  var summary: String
  var lemmas: String
  var data: [String: JSONValue]
  var children: [RootedTreeNode]
  /// The fully resolved edge type — the own value, else the inherited value.
  var edgeType: String
}

/// The parsed form of a RootedTree JSON document: the `edgeType` and the
/// `root` tree. The document's identity — fresh ZUIDs are assigned at ingest
/// by `toGraph()`; nodes carry none unless the file supplies one.
///
/// The public surface is deliberately small:
/// - `RootedTree.fromJSON(_ text:)` — parse and validate.
/// - `toJSON()` — the canonical text form.
/// - `edgeType` — the document-level fallback default: the edge type used when no ancestor in the tree sets its own.
/// - `toGraph()` — build an `InMemoryGraph` from the tree.
public struct RootedTree: Equatable, Sendable {
  /// The `type` const of the RootedTree schema — the URI a file must carry.
  public static let schemaURI =
    "https://raw.githubusercontent.com/sc-voice/iapapo/main/graph/tree/schema.json"

  /// The document-level fallback default — the edge type used when no ancestor in the tree sets its own.
  public let edgeType: String

  /// The root node. Not part of the public contract; the ingester reads it.
  /// Internal, so `RootedTreeNode` never leaks into the public API.
  let root: RootedTreeNode

  /// - Parameters:
  ///   - edgeType: the document-level fallback default.
  ///   - root: the root node.
  init(edgeType: String, root: RootedTreeNode) {
    self.edgeType = edgeType
    self.root = root
  }

  /// Parses and validates a RootedTree JSON document.
  ///
  /// - Parameter text: the JSON text.
  /// - Returns: the validated tree.
  /// - Throws: `RootedTreeError` — see the enum for the rules.
  public static func fromJSON(_ text: String) throws -> RootedTree {
    let value: JSONValue
    do {
      value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    } catch {
      throw RootedTreeError.malformedJSON(error.localizedDescription)
    }
    guard case let .object(object) = value else {
      throw RootedTreeError.malformedJSON("document must be an object")
    }
    // The embedded schema is the contract: a document that fails it is never
    // accepted. On schema failure, fall through to the manual parser so the
    // specific manual error is thrown when one applies — only a document that
    // fails the schema while passing the manual checks is rejected outright.
    if let failure = schemaFailure(text) {
      do {
        _ = try parseDocument(object: object)
      } catch {
        throw error
      }
      throw RootedTreeError.schemaValidationFailed(failure)
    }
    return try parseDocument(object: object)
  }

  /// The embedded RootedTree schema text, or nil if it cannot be read.
  static var embeddedSchemaText: String? {
    Bundle.module.url(forResource: "tree-schema", withExtension: "json")
      .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
  }

  /// Validates `text` against the embedded schema. Returns the failure
  /// details, or nil when the document is valid.
  private static func schemaFailure(_ text: String) -> String? {
    guard let schemaText = embeddedSchemaText else {
      return "embedded schema not found"
    }
    guard let schema = try? Schema(instance: schemaText) else {
      return "embedded schema invalid"
    }
    guard let result = try? schema.validate(instance: text) else {
      return "schema validation could not run"
    }
    guard !result.isValid else { return nil }
    return (try? result.renderedOutput(level: .basic).serialized(options: .pretty))
      ?? "(could not render)"
  }

  private static func parseDocument(object: [String: JSONValue]) throws -> RootedTree {
    let known: Set<String> = ["type", "edgeType", "root"]
    if let extra = Set(object.keys).subtracting(known).sorted().first {
      throw RootedTreeError.unknownKey(extra, path: "root")
    }
    guard case let .string(type) = object["type"], !type.isEmpty else {
      throw RootedTreeError.unsupportedType("missing")
    }
    guard type == schemaURI else {
      throw RootedTreeError.unsupportedType(type)
    }
    guard case let .string(edgeType) = object["edgeType"], !edgeType.isEmpty else {
      throw RootedTreeError.invalidEdgeType(
        object["edgeType"] != nil ? "not a string" : "missing")
    }
    guard case let .object(rootObject) = object["root"] else {
      throw RootedTreeError.missingRoot
    }
    let root = try parseNode(rootObject, path: "root", inherited: edgeType)
    return RootedTree(edgeType: edgeType, root: root)
  }



  /// The canonical text form: 2-space indent, sorted keys, no escaped slashes.
  /// Byte-stable — equal trees give equal text.
  /// - Throws: `RootedTreeError.encodingFailed` if the value cannot be encoded.
  public func toJSON() throws -> String {
    let object: [String: JSONValue] = [
      "type": .string(Self.schemaURI),
      "edgeType": .string(edgeType),
      "root": try root.jsonValue(inherited: edgeType),
    ]
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    do {
      let compact = String(decoding: try encoder.encode(object), as: UTF8.self)
      return GraphSnapshot.indented(compact)
    } catch {
      throw RootedTreeError.encodingFailed
    }
  }

  /// Builds an `InMemoryGraph` from this tree.
  ///
  /// Every tree node becomes one `Node` — with its supplied ZUID, or a fresh one
  /// in document order — and every parent→child link becomes one `Edge` of the
  /// parent's resolved `edgeType` — the parent's own, else the nearest ancestor's,
  /// else the document-level `edgeType`. Nodes and edges are created in document
  /// order, so their zuids sort in that order too. The graph is built through
  /// `apply(_:)`, so a failure anywhere discards the whole batch.
  ///
  /// - Returns: a new `InMemoryGraph` holding the tree's nodes and edges.
  /// - Throws: any error from the graph store.
  public func toGraph() async throws -> InMemoryGraph {
    var writes: [GraphWrite] = []
    build(node: root, parentZuid: nil, parentEdgeType: nil, writes: &writes)
    let graph = InMemoryGraph()
    try await graph.apply(writes)
    return graph
  }

  /// Creates one node for `node` and, when it has a parent, one edge from the
  /// parent to the node. The edge type is the parent's resolved `edgeType`.
  /// Child nodes and edges follow the parent's, keeping document order.
  private func build(
    node: RootedTreeNode,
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

  private static func parseNode(
    _ object: [String: JSONValue],
    path: String,
    inherited: String,
  ) throws -> RootedTreeNode {
    let known: Set<String> = ["zuid", "labels", "name", "summary", "lemmas", "data", "children", "edgeType"]
    if let extra = Set(object.keys).subtracting(known).sorted().first {
      throw RootedTreeError.unknownKey(extra, path: path)
    }
    guard case let .array(labelValues) = object["labels"], !labelValues.isEmpty else {
      throw RootedTreeError.invalidLabels(path: path)
    }
    var labels: Set<String> = []
    for label in labelValues {
      guard case let .string(text) = label, !text.isEmpty else {
        throw RootedTreeError.invalidLabels(path: path)
      }
      labels.insert(text)
    }
    var ownEdgeType: String? = nil
    if let value = object["edgeType"] {
      guard case let .string(text) = value else {
        throw RootedTreeError.invalidEdgeType("not a string")
      }
      guard !text.isEmpty else {
        throw RootedTreeError.invalidEdgeType("empty")
      }
      ownEdgeType = text
    }
    let edgeType = ownEdgeType ?? inherited
    var zuid: ZUID? = nil
    if let zuidValue = object["zuid"] {
      guard case let .string(text) = zuidValue else {
        throw RootedTreeError.invalidZUID(path: path)
      }
      do {
        zuid = try ZUID.fromString(text)
      } catch {
        throw RootedTreeError.invalidZUID(path: path)
      }
    }
    let name = try stringField(object["name"], "name", path: path)
    let summary = try stringField(object["summary"], "summary", path: path)
    let lemmas = try stringField(object["lemmas"], "lemmas", path: path)
    var data: [String: JSONValue] = [:]
    if let dataValue = object["data"] {
      guard case let .object(object) = dataValue else {
        throw RootedTreeError.invalidData(path: path)
      }
      data = object
    }
    var children: [RootedTreeNode] = []
    if let childrenValue = object["children"] {
      guard case let .array(childrenArray) = childrenValue else {
        throw RootedTreeError.invalidChildren(path: path)
      }
      for (index, childValue) in childrenArray.enumerated() {
        guard case let .object(childObject) = childValue else {
          throw RootedTreeError.invalidChildren(path: "\(path).children[\(index)]")
        }
        children.append(try parseNode(childObject, path: "\(path).children[\(index)]", inherited: edgeType))
      }
    }
    return RootedTreeNode(
      zuid: zuid,
      labels: labels,
      name: name,
      summary: summary,
      lemmas: lemmas,
      data: data,
      children: children,
      edgeType: edgeType,
    )
  }

  private static func stringField(_ value: JSONValue?, _ name: String, path: String) throws -> String {
    guard let value else { return "" }
    guard case let .string(text) = value else {
      throw RootedTreeError.invalidField(name, path: path)
    }
    return text
  }
}

private extension RootedTreeNode {
  /// The canonical JSON object form of this node. Empty fields are omitted;
  /// `edgeType` is written only when it overrides the inherited value.
  func jsonValue(inherited: String) throws -> JSONValue {
    var object: [String: JSONValue] = [
      "labels": .array(labels.sorted().map { .string($0) }),
    ]
    if edgeType != inherited {
      object["edgeType"] = .string(edgeType)
    }
    if let zuid {
      object["zuid"] = .string(zuid.text)
    }
    if !name.isEmpty {
      object["name"] = .string(name)
    }
    if !summary.isEmpty {
      object["summary"] = .string(summary)
    }
    if !lemmas.isEmpty {
      object["lemmas"] = .string(lemmas)
    }
    if !data.isEmpty {
      object["data"] = .object(data)
    }
    if !children.isEmpty {
      object["children"] = .array(try children.map { try $0.jsonValue(inherited: edgeType) })
    }
    return .object(object)
  }
}
