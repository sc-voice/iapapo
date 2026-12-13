import Foundation

/// Errors thrown while building a `PredicateGraph`.
public enum PredicateGraphError: Error, Equatable {
  /// The predicate tree is malformed. `node` names the failing node. For a
  /// graph-level fault, such as an empty graph, it is the snapshot's own zuid.
  case invalid(node: ZUID, reason: String)
}

/// A validated predicate tree, stored as a `GraphSnapshot`. It is the one
/// `NodeFilter` that stores can compile. Nodes carry `Predicate.and`,
/// `Predicate.or`, `Predicate.not`, or `Predicate.compare` labels, and
/// `predicate` edges run from parent to child.
///
/// Evaluation uses SQL's three-valued logic. A comparison on a missing or null
/// `data` value is unknown. A node matches only when the whole tree is true.
/// See doc 07Xb7O (findNodes and PredicateGraph).
public struct PredicateGraph: NodeFilter {
  private let root: ZUID
  private let kinds: [ZUID: Kind]
  private let children: [ZUID: [ZUID]]

  private enum Kind {
    case and
    case or
    case not
    case compare(Compare)
    case constant(Bool)
  }

  private struct Compare {
    let field: Field
    let op: Op
    let value: JSONValue
  }

  private enum Field {
    case zuid
    case labels
    case name
    case summary
    case lemmas
    case data(key: String)
  }

  private enum Op: String {
    case eq, ne, lt, le, gt, ge, contains
  }

  private enum Truth {
    case yes
    case no
    case unknown
  }

  /// Validates `snapshot` as a predicate tree.
  /// - Throws: `PredicateGraphError.invalid` for a malformed tree.
  public init(_ snapshot: GraphSnapshot) throws {
    var byZuid: [ZUID: Node] = [:]
    for node in snapshot.nodes {
      guard byZuid.updateValue(node, forKey: node.zuid) == nil else {
        throw PredicateGraphError.invalid(node: node.zuid, reason: "duplicate node")
      }
    }

    var childZuids: [ZUID: [ZUID]] = [:]
    var parents: [ZUID: ZUID] = [:]
    for edge in snapshot.edges.sorted(by: { $0.zuid < $1.zuid }) {
      guard edge.type == "predicate" else {
        throw PredicateGraphError.invalid(node: edge.fromZUID, reason: "edge type must be predicate")
      }
      guard byZuid[edge.fromZUID] != nil else {
        throw PredicateGraphError.invalid(node: edge.fromZUID, reason: "edge starts at a missing node")
      }
      guard byZuid[edge.toZUID] != nil else {
        throw PredicateGraphError.invalid(node: edge.toZUID, reason: "edge ends at a missing node")
      }
      guard parents.updateValue(edge.fromZUID, forKey: edge.toZUID) == nil else {
        throw PredicateGraphError.invalid(node: edge.toZUID, reason: "node has more than one parent")
      }
      childZuids[edge.fromZUID, default: []].append(edge.toZUID)
    }

    let roots = byZuid.keys.filter { parents[$0] == nil }.sorted()
    guard let root = roots.first else {
      guard let start = byZuid.keys.min() else {
        throw PredicateGraphError.invalid(node: snapshot.zuid, reason: "empty graph")
      }
      // Every node has a parent, so following parents must eventually repeat a
      // node. The repeated node lies on a cycle.
      var seen = Set<ZUID>()
      var current = start
      while seen.insert(current).inserted, let parent = parents[current] {
        current = parent
      }
      throw PredicateGraphError.invalid(node: current, reason: "cycle: no root")
    }
    guard roots.count == 1 else {
      throw PredicateGraphError.invalid(node: roots[1], reason: "more than one root")
    }

    var kinds: [ZUID: Kind] = [:]
    for node in byZuid.values.sorted(by: { $0.zuid < $1.zuid }) {
      kinds[node.zuid] = try Self.kind(of: node, childCount: childZuids[node.zuid]?.count ?? 0)
    }

    var reached = Set<ZUID>()
    var stack = [root]
    while let id = stack.popLast() {
      guard reached.insert(id).inserted else { continue }
      stack.append(contentsOf: childZuids[id] ?? [])
    }
    if let orphan = byZuid.keys.sorted().first(where: { !reached.contains($0) }) {
      throw PredicateGraphError.invalid(node: orphan, reason: "not reachable from the root")
    }

    self.root = root
    self.kinds = kinds
    self.children = childZuids
  }

  /// Snapshots `graph` and validates the result as a predicate tree.
  /// - Throws: `PredicateGraphError.invalid` for a malformed tree.
  public static func make(graph: InMemoryGraph) async throws -> PredicateGraph {
    try PredicateGraph(await GraphSnapshot.fromGraph(graph))
  }

  /// Whether `dataNode` meets the whole predicate tree. Only a true result
  /// matches; unknown and false do not.
  public func matchesNode(dataNode: Node) -> Bool {
    truth(root, dataNode) == .yes
  }

  private func truth(_ id: ZUID, _ node: Node) -> Truth {
    guard let kind = kinds[id] else { return .unknown }
    let childTruths = (children[id] ?? []).map { truth($0, node) }
    switch kind {
    case .and:
      return Self.and(childTruths)
    case .or:
      return Self.or(childTruths)
    case .not:
      return Self.not(childTruths.first ?? .unknown)
    case let .compare(compare):
      return Self.compareTruth(compare, node)
    case let .constant(value):
      return value ? .yes : .no
    }
  }

  private static func and(_ truths: [Truth]) -> Truth {
    if truths.contains(.no) { return .no }
    if truths.allSatisfy({ $0 == .yes }) { return .yes }
    return .unknown
  }

  private static func or(_ truths: [Truth]) -> Truth {
    if truths.contains(.yes) { return .yes }
    if truths.allSatisfy({ $0 == .no }) { return .no }
    return .unknown
  }

  private static func not(_ truth: Truth) -> Truth {
    switch truth {
    case .yes: return .no
    case .no: return .yes
    case .unknown: return .unknown
    }
  }

  private static func compareTruth(_ compare: Compare, _ node: Node) -> Truth {
    if compare.value == .null { return .unknown }
    if case .labels = compare.field {
      guard case let .string(label) = compare.value else { return .unknown }
      return node.labels.contains(label) ? .yes : .no
    }
    guard let actual = fieldValue(compare.field, node) else { return .unknown }
    return compareValues(actual, compare.op, compare.value)
  }

  /// The value of `field` on `node`, or nil when it is absent or null.
  private static func fieldValue(_ field: Field, _ node: Node) -> JSONValue? {
    switch field {
    case .zuid: return .string(node.zuid.text)
    case .labels: return nil
    case .name: return .string(node.name)
    case .summary: return .string(node.summary)
    case .lemmas: return .string(node.lemmas)
    case let .data(key):
      guard let value = node.data[key], value != .null else { return nil }
      return value
    }
  }

  private static func compareValues(_ actual: JSONValue, _ op: Op, _ expected: JSONValue) -> Truth {
    switch (actual, expected) {
    case let (.string(a), .string(e)):
      if op == .contains { return a.contains(e) ? .yes : .no }
      return ordered(a, op, e)
    case let (.number(a), .number(e)):
      if op == .contains { return .unknown }
      return ordered(a, op, e)
    case let (.bool(a), .bool(e)):
      switch op {
      case .eq: return a == e ? .yes : .no
      case .ne: return a != e ? .yes : .no
      default: return .unknown
      }
    default:
      return .unknown
    }
  }

  private static func ordered<T: Comparable>(_ a: T, _ op: Op, _ b: T) -> Truth {
    let result: Bool
    switch op {
    case .eq: result = a == b
    case .ne: result = a != b
    case .lt: result = a < b
    case .le: result = a <= b
    case .gt: result = a > b
    case .ge: result = a >= b
    case .contains: return .unknown
    }
    return result ? .yes : .no
  }

  private static func invalid(_ node: ZUID, _ reason: String) -> PredicateGraphError {
    .invalid(node: node, reason: reason)
  }

  private static func kind(of node: Node, childCount: Int) throws -> Kind {
    let predicateLabels = node.labels.filter { $0.hasPrefix("Predicate.") }
    guard predicateLabels.count == 1, let label = predicateLabels.first else {
      throw invalid(node.zuid, "needs exactly one Predicate label")
    }
    switch label {
    case "Predicate.and", "Predicate.or":
      guard childCount >= 1 else { throw invalid(node.zuid, "\(label) needs at least one child") }
      return label == "Predicate.and" ? .and : .or
    case "Predicate.not":
      guard childCount == 1 else { throw invalid(node.zuid, "Predicate.not needs exactly one child") }
      return .not
    case "Predicate.true", "Predicate.false":
      guard childCount == 0 else { throw invalid(node.zuid, "\(label) takes no children") }
      return .constant(label == "Predicate.true")
    case "Predicate.compare":
      guard childCount == 0 else { throw invalid(node.zuid, "Predicate.compare takes no children") }
      return .compare(try compare(of: node))
    default:
      throw invalid(node.zuid, "unknown predicate label \(label)")
    }
  }

  private static func compare(of node: Node) throws -> Compare {
    func text(_ key: String) -> String? {
      if case let .string(value)? = node.data[key] { return value }
      return nil
    }
    guard let fieldName = text("field") else {
      throw invalid(node.zuid, "compare needs a string field")
    }
    guard let opName = text("op"), let op = Op(rawValue: opName) else {
      throw invalid(node.zuid, "compare needs a known op")
    }
    guard let value = node.data["value"] else {
      throw invalid(node.zuid, "compare needs a value")
    }
    let field: Field
    switch fieldName {
    case "zuid": field = .zuid
    case "labels": field = .labels
    case "name": field = .name
    case "summary": field = .summary
    case "lemmas": field = .lemmas
    case "data":
      guard let key = text("key"), !key.isEmpty else {
        throw invalid(node.zuid, "a data field needs a non-empty key")
      }
      field = .data(key: key)
    default:
      throw invalid(node.zuid, "unknown field \(fieldName)")
    }
    if case .labels = field {
      guard op == .contains else { throw invalid(node.zuid, "labels supports only contains") }
      guard case .string = value else { throw invalid(node.zuid, "labels needs a string value") }
    }
    return Compare(field: field, op: op, value: value)
  }
}
