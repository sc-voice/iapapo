import Foundation
import Testing

@testable import VACore

private func node(
  _ labels: Set<String> = [],
  name: String = "",
  data: [String: JSONValue] = [:],
) -> Node {
  Node(zuid: ZUID.create(), labels: labels, name: name, summary: "", lemmas: "", data: data)
}

private func predicateEdge(_ from: Node, _ to: Node) -> Edge {
  Edge(zuid: ZUID.create(), type: "predicate", fromZUID: from.zuid, toZUID: to.zuid)
}

private func compareNode(
  field: String,
  op: String,
  value: JSONValue,
  key: String? = nil,
) -> Node {
  var data: [String: JSONValue] = [
    "field": .string(field),
    "op": .string(op),
    "value": value,
  ]
  if let key { data["key"] = .string(key) }
  return node(["Predicate.compare"], data: data)
}

private func snapshot(_ nodes: [Node], _ edges: [Edge] = []) -> GraphSnapshot {
  GraphSnapshot(zuid: ZUID.create(), nodes: nodes, edges: edges)
}

/// A predicate `Predicate.compare` on `data[key]` equal to `value`.
private func dataEquals(_ key: String, _ value: String) -> GraphSnapshot {
  snapshot([compareNode(field: "data", op: "eq", value: .string(value), key: key)])
}

@Test func nameContainsMatchesSubstring() throws {
  let root = compareNode(field: "name", op: "contains", value: .string("Bob"))
  let predicate = try PredicateGraph(snapshot([root]))
  #expect(predicate.matchesNode(dataNode: node(name: "Bobby")))
  #expect(!predicate.matchesNode(dataNode: node(name: "Alice")))
}

@Test func missingDataKeyDoesNotMatchEquals() throws {
  let predicate = try PredicateGraph(dataEquals("city", "Boston"))
  #expect(predicate.matchesNode(dataNode: node(data: ["city": .string("Boston")])))
  #expect(!predicate.matchesNode(dataNode: node()))
}

@Test func notOfMissingDataKeyDoesNotMatch() throws {
  let negated = node(["Predicate.not"])
  let compare = compareNode(field: "data", op: "eq", value: .string("Boston"), key: "city")
  let predicate = try PredicateGraph(snapshot([negated, compare], [predicateEdge(negated, compare)]))
  // Unknown negated is unknown, so a node with no city does not match.
  #expect(!predicate.matchesNode(dataNode: node()))
  #expect(!predicate.matchesNode(dataNode: node(data: ["city": .string("Boston")])))
  #expect(predicate.matchesNode(dataNode: node(data: ["city": .string("Oslo")])))
}

@Test func nullDataValueIsUnknown() throws {
  let predicate = try PredicateGraph(dataEquals("city", "Boston"))
  #expect(!predicate.matchesNode(dataNode: node(data: ["city": .null])))
}

@Test func andAndOrCombineChildren() throws {
  let and = node(["Predicate.and"])
  let or = node(["Predicate.or"])
  let name = compareNode(field: "name", op: "contains", value: .string("a"))
  let year = compareNode(field: "data", op: "gt", value: .number(1990), key: "year")
  let other = compareNode(field: "name", op: "eq", value: .string("zed"))
  let predicate = try PredicateGraph(snapshot(
    [and, or, name, year, other],
    [predicateEdge(and, or), predicateEdge(or, name), predicateEdge(or, other), predicateEdge(and, year)],
  ))
  // The root is `and`: it needs a name containing "a" (or equal to "zed") and a year above 1990.
  #expect(predicate.matchesNode(dataNode: node(name: "Ana", data: ["year": .number(2000)])))
  #expect(!predicate.matchesNode(dataNode: node(name: "Ana", data: ["year": .number(1980)])))
  #expect(!predicate.matchesNode(dataNode: node(name: "Bo", data: ["year": .number(2000)])))
}

@Test func labelsSupportContainsOnly() throws {
  let root = compareNode(field: "labels", op: "contains", value: .string("Person"))
  let predicate = try PredicateGraph(snapshot([root]))
  #expect(predicate.matchesNode(dataNode: node(["Person"])))
  #expect(!predicate.matchesNode(dataNode: node(["Place"])))
}

@Test func emptyGraphIsRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([]))
  }
}

@Test func twoRootsAreRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([
      compareNode(field: "name", op: "eq", value: .string("a")),
      compareNode(field: "name", op: "eq", value: .string("b")),
    ]))
  }
}

@Test func cycleIsRejected() {
  let a = node(["Predicate.and"])
  let b = node(["Predicate.and"])
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([a, b], [predicateEdge(a, b), predicateEdge(b, a)]))
  }
}

@Test func notWithTwoChildrenIsRejected() {
  let negated = node(["Predicate.not"])
  let one = compareNode(field: "name", op: "eq", value: .string("a"))
  let two = compareNode(field: "name", op: "eq", value: .string("b"))
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot(
      [negated, one, two],
      [predicateEdge(negated, one), predicateEdge(negated, two)],
    ))
  }
}

@Test func unknownFieldIsRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([compareNode(field: "colour", op: "eq", value: .string("red"))]))
  }
}

@Test func labelsWithEqualsIsRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([compareNode(field: "labels", op: "eq", value: .string("Person"))]))
  }
}

@Test func dataFieldWithoutKeyIsRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([compareNode(field: "data", op: "eq", value: .string("x"))]))
  }
}

@Test func nonPredicateEdgeIsRejected() throws {
  let a = compareNode(field: "name", op: "eq", value: .string("a"))
  let b = compareNode(field: "name", op: "eq", value: .string("b"))
  let wrong = Edge(zuid: ZUID.create(), type: "contains", fromZUID: a.zuid, toZUID: b.zuid)
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([a, b], [wrong]))
  }
}

@Test func makeSnapshotsALiveGraph() async throws {
  let graph = InMemoryGraph()
  let root = compareNode(field: "name", op: "eq", value: .string("keep"))
  _ = try await graph.createNode(root)
  let predicate = try await PredicateGraph.make(graph: graph)
  #expect(predicate.matchesNode(dataNode: node(name: "keep")))
}

@Test func findNodesReturnsMatchesInAscendingZuidOrder() async throws {
  let graph = InMemoryGraph()
  var created: [Node] = []
  for name in ["keep", "drop", "keep", "keep"] {
    let n = node(name: name)
    _ = try await graph.createNode(n)
    created.append(n)
  }
  let filter = try PredicateGraph(snapshot([
    compareNode(field: "name", op: "eq", value: .string("keep")),
  ]))
  let all = try await graph.findNodes(filter: filter, options: nil)
  #expect(all.map(\.zuid) == created.filter { $0.name == "keep" }.map(\.zuid))
  let limited = try await graph.findNodes(filter: filter, options: FindNodesOptions(limit: 2))
  #expect(limited.map(\.zuid) == Array(all.prefix(2)).map(\.zuid))
}

@Test func findNodesZeroLimitReturnsNothing() async throws {
  let graph = InMemoryGraph()
  _ = try await graph.createNode(node(name: "keep"))
  let filter = try PredicateGraph(snapshot([
    compareNode(field: "name", op: "eq", value: .string("keep")),
  ]))
  #expect(try await graph.findNodes(filter: filter, options: FindNodesOptions(limit: 0)).isEmpty)
}

@Test func findNodesNegativeLimitThrows() async throws {
  let graph = InMemoryGraph()
  let filter = try PredicateGraph(snapshot([
    compareNode(field: "name", op: "eq", value: .string("keep")),
  ]))
  await #expect(throws: FindNodesError.negativeLimit(-1)) {
    try await graph.findNodes(filter: filter, options: FindNodesOptions(limit: -1))
  }
}

@Test func dataFieldWithEmptyKeyIsRejected() {
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([compareNode(field: "data", op: "eq", value: .string("x"), key: "")]))
  }
}

@Test func emptyGraphReportsSnapshotZuid() throws {
  let empty = snapshot([])
  #expect(throws: PredicateGraphError.invalid(node: empty.zuid, reason: "empty graph")) {
    try PredicateGraph(empty)
  }
}

@Test func cycleWithoutRootReportsACycleNode() throws {
  let a = node(["Predicate.and"])
  let b = node(["Predicate.and"])
  #expect(throws: PredicateGraphError.invalid(node: a.zuid, reason: "cycle: no root")) {
    try PredicateGraph(snapshot([a, b], [predicateEdge(a, b), predicateEdge(b, a)]))
  }
}

@Test func predicateTrueMatchesEveryNodeAndFalseMatchesNone() throws {
  let truth = try PredicateGraph(snapshot([node(["Predicate.true"])]))
  let falsity = try PredicateGraph(snapshot([node(["Predicate.false"])]))
  #expect(truth.matchesNode(dataNode: node()))
  #expect(!falsity.matchesNode(dataNode: node()))
}

@Test func predicateConstantWithChildIsRejected() {
  let constant = node(["Predicate.true"])
  let child = compareNode(field: "name", op: "eq", value: .string("a"))
  #expect(throws: PredicateGraphError.self) {
    try PredicateGraph(snapshot([constant, child], [predicateEdge(constant, child)]))
  }
}
