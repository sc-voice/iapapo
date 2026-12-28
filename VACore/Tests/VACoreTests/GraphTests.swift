import Foundation
import Testing
@testable import VACore

/// Builds a node with a fresh ZUID. Generator IDs increase with creation order,
/// so tests that create nodes in order can rely on zuid sorting.
private func makeNode(
  name: String = "",
  labels: Set<String> = [],
  lemmas: String = "",
) -> Node {
  Node(
    zuid: ZUID(),
    labels: labels,
    name: name,
    summary: "",
    lemmas: lemmas,
    data: ["name": .string("fixture")],
  )
}

/// Builds an edge with a fresh ZUID, created in call order like `makeNode`.
private func makeEdge(
  type: String,
  from: Node,
  to: Node,
) -> Edge {
  Edge(
    zuid: ZUID(),
    type: type,
    fromZUID: from.zuid,
    toZUID: to.zuid,
    data: ["weight": .number(2)],
  )
}

// MARK: - Nodes

@Test func createAndGetNodeRoundTrips() async throws {
  let graph = InMemoryGraph()
  let node = makeNode()
  _ = try await graph.createNode(node)
  #expect(await graph.getNode(node.zuid) == node)
}

@Test func createNodeRejectsDuplicateZUID() async throws {
  let graph = InMemoryGraph()
  let node = makeNode()
  _ = try await graph.createNode(node)
  await #expect(throws: GraphError.nodeExists(node.zuid)) {
    try await graph.createNode(node)
  }
}

@Test func updateNodeReplacesFields() async throws {
  let graph = InMemoryGraph()
  let node = makeNode(labels: ["Person"])
  _ = try await graph.createNode(node)
  let renamed = Node(
    zuid: node.zuid,
    labels: ["Person", "Contact"],
    summary: "new",
    lemmas: "",
    data: [:],
  )
  #expect(try await graph.updateNode(renamed) == renamed)
  #expect(await graph.getNode(node.zuid) == renamed)
}

@Test func updateNodeRejectsMissingNode() async {
  let graph = InMemoryGraph()
  let node = makeNode()
  await #expect(throws: GraphError.nodeNotFound(node.zuid)) {
    try await graph.updateNode(node)
  }
}

@Test func deleteNodeReturnsBeforeImageAndKeepsEdges() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  #expect(try await graph.deleteNode(b.zuid) == b)
  #expect(await graph.getNode(b.zuid) == nil)
  #expect(await graph.getEdge(edge.zuid) == edge)
}

@Test func deleteNodeRefusesWhenProtectedEdgePointsAtIt() async throws {
  let graph = InMemoryGraph()
  let source = makeNode()
  let target = makeNode()
  _ = try await graph.createNode(source)
  _ = try await graph.createNode(target)
  _ = try await graph.createEdge(makeEdge(type: "Proxy", from: source, to: target))

  await #expect(throws: GraphError.deleteRefused(target.zuid)) {
    try await graph.deleteNode(target.zuid)
  }
  #expect(await graph.getNode(target.zuid) == target)
}

@Test func deleteNodeAllowsUnprotectedIncomingEdge() async throws {
  let graph = InMemoryGraph()
  let source = makeNode()
  let target = makeNode()
  _ = try await graph.createNode(source)
  _ = try await graph.createNode(target)
  _ = try await graph.createEdge(makeEdge(type: "passage", from: source, to: target))

  #expect(try await graph.deleteNode(target.zuid) == target)
}

@Test func customProtectedEdgeTypesReplaceDefaults() async throws {
  let graph = InMemoryGraph(protectedEdgeTypes: ["passage"])
  let source = makeNode()
  let target = makeNode()
  _ = try await graph.createNode(source)
  _ = try await graph.createNode(target)
  _ = try await graph.createEdge(makeEdge(type: "passage", from: source, to: target))

  await #expect(throws: GraphError.deleteRefused(target.zuid)) {
    try await graph.deleteNode(target.zuid)
  }
}

// MARK: - Edges

@Test func createEdgeRequiresBothEndpoints() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  let edge = makeEdge(type: "passage", from: a, to: b)

  await #expect(throws: GraphError.endpointNotFound(b.zuid)) {
    try await graph.createEdge(edge)
  }
  #expect(await graph.getEdge(edge.zuid) == nil)
}

@Test func createEdgeRejectsDuplicateZUID() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  await #expect(throws: GraphError.edgeExists(edge.zuid)) {
    try await graph.createEdge(edge)
  }
}

@Test func updateEdgeCanChangeEndpoint() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  let c = makeNode()
  for node in [a, b, c] { _ = try await graph.createNode(node) }
  let edge = makeEdge(type: "father", from: a, to: b)
  _ = try await graph.createEdge(edge)

  let moved = Edge(
    zuid: edge.zuid,
    type: "father",
    fromZUID: a.zuid,
    toZUID: c.zuid,
  )
  #expect(try await graph.updateEdge(moved) == moved)
  #expect(await graph.getEdge(edge.zuid) == moved)
}

@Test func updateEdgeRejectsMissingEdge() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)

  await #expect(throws: GraphError.edgeNotFound(edge.zuid)) {
    try await graph.updateEdge(edge)
  }
}

@Test func deleteEdgeReturnsBeforeImage() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  #expect(try await graph.deleteEdge(edge.zuid) == edge)
  #expect(await graph.getEdge(edge.zuid) == nil)
  await #expect(throws: GraphError.edgeNotFound(edge.zuid)) {
    try await graph.deleteEdge(edge.zuid)
  }
}

// MARK: - Traversal

@Test func edgesHonorDirectionAndType() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  let c = makeNode()
  for node in [a, b, c] { _ = try await graph.createNode(node) }
  let ab = makeEdge(type: "passage", from: a, to: b)
  let cb = makeEdge(type: "mainProject", from: c, to: b)
  _ = try await graph.createEdge(ab)
  _ = try await graph.createEdge(cb)

  #expect(await graph.edges(from: a.zuid, type: nil, direction: .outgoing) == [ab])
  #expect(await graph.edges(from: b.zuid, type: nil, direction: .incoming) == [ab, cb])
  #expect(await graph.edges(from: b.zuid, type: nil, direction: .undirected) == [ab, cb])
  #expect(await graph.edges(from: b.zuid, type: "passage", direction: .incoming) == [ab])
  #expect(await graph.edges(from: a.zuid, type: "mainProject", direction: .undirected) == [])
}

@Test func countEdgesCountsIncomingByType() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  let c = makeNode()
  for node in [a, b, c] { _ = try await graph.createNode(node) }
  _ = try await graph.createEdge(makeEdge(type: "passage", from: a, to: b))
  _ = try await graph.createEdge(makeEdge(type: "mainProject", from: c, to: b))

  #expect(await graph.countEdges(to: b.zuid, type: nil) == 2)
  #expect(await graph.countEdges(to: b.zuid, type: "passage") == 1)
  #expect(await graph.countEdges(to: a.zuid, type: nil) == 0)
}

/// A predicate matching nodes that carry `label`.
private func labelled(_ label: String) throws -> PredicateGraph {
  try PredicateGraph(GraphSnapshot(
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
}

/// A predicate matching every node.
private func everything() throws -> PredicateGraph {
  try PredicateGraph(GraphSnapshot(
    zuid: ZUID.create(),
    nodes: [Node(zuid: ZUID.create(), labels: ["Predicate.true"], summary: "", lemmas: "", data: [:])],
    edges: [],
  ))
}

@Test func findNodesFiltersByLabelsAndLimits() async throws {
  let graph = InMemoryGraph()
  let person = makeNode(labels: ["Person"])
  let contact = makeNode(labels: ["Person", "Contact"])
  let place = makeNode(labels: ["Place"])
  for node in [person, contact, place] { _ = try await graph.createNode(node) }

  #expect(try await graph.findNodes(filter: labelled("Person"), options: nil) == [person, contact])
  #expect(try await graph.findNodes(filter: labelled("Contact"), options: FindNodesOptions(limit: 1)) == [contact])
  #expect(try await graph.findNodes(filter: everything(), options: FindNodesOptions(limit: 2)) == [person, contact])
}

/// Nodes are inserted out of zuid order. `findNodes` must still return them in
/// ascending zuid order, and `limit` must keep the first N in that order.
@Test func findNodesReturnsAscendingZUIDRegardlessOfInsertOrder() async throws {
  let graph = InMemoryGraph()
  let first = makeNode(labels: ["Item"])
  let second = makeNode(labels: ["Item"])
  let third = makeNode(labels: ["Item"])
  #expect(first.zuid < second.zuid && second.zuid < third.zuid)

  for node in [third, first, second] { _ = try await graph.createNode(node) }

  let all = try await graph.findNodes(filter: everything(), options: nil)
  #expect(all.map(\.zuid) == [first.zuid, second.zuid, third.zuid])
  let limited = try await graph.findNodes(filter: everything(), options: FindNodesOptions(limit: 2))
  #expect(limited.map(\.zuid) == [first.zuid, second.zuid])
}

@Test func fullTextSearchMatchesWholeTokensOnly() async throws {
  let graph = InMemoryGraph()
  let usmc = makeNode(labels: ["Person"], lemmas: "bob usmc veteran")
  let bobby = makeNode(labels: ["Person"], lemmas: "bobby usmc")
  _ = try await graph.createNode(usmc)
  _ = try await graph.createNode(bobby)

  #expect(await graph.fullTextSearch("bob", labels: LabelQuery(), limit: 10) == [usmc])
  #expect(await graph.fullTextSearch("usmc veteran", labels: LabelQuery(), limit: 10)
    == [usmc])
  #expect(await graph.fullTextSearch("usmc", labels: LabelQuery(), limit: 1) == [usmc])
  #expect(await graph.fullTextSearch("navy", labels: LabelQuery(), limit: 10) == [])
}

@Test func fullTextSearchAppliesLabelFilter() async throws {
  let graph = InMemoryGraph()
  let person = makeNode(labels: ["Person"], lemmas: "bob")
  let place = makeNode(labels: ["Place"], lemmas: "bob")
  _ = try await graph.createNode(person)
  _ = try await graph.createNode(place)

  #expect(await graph.fullTextSearch(
    "bob",
    labels: LabelQuery(all: ["Person"]),
    limit: 10,
  ) == [person])
}

// MARK: - Batch

@Test func applyCommitsAllWrites() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  let edge = makeEdge(type: "passage", from: a, to: b)
  try await graph.apply([
    .createNode(a),
    .createNode(b),
    .createEdge(edge),
  ])
  #expect(await graph.getEdge(edge.zuid) == edge)
}

@Test func applyRollsBackOnFailure() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  let missing = makeNode()

  await #expect(throws: GraphError.endpointNotFound(missing.zuid)) {
    try await graph.apply([
      .createNode(b),
      .createEdge(makeEdge(type: "passage", from: a, to: missing)),
    ])
  }
  #expect(await graph.getNode(b.zuid) == nil)
  #expect(await graph.getNode(a.zuid) == a)
}

@Test func applyMutatingBatchCommits() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  let renamed = Node(
    zuid: a.zuid,
    labels: ["Changed"],
    summary: "new",
    lemmas: "",
    data: [:],
  )
  let retargeted = Edge(
    zuid: edge.zuid,
    type: "mainProject",
    fromZUID: a.zuid,
    toZUID: b.zuid,
  )
  try await graph.apply([
    .updateNode(renamed),
    .updateEdge(retargeted),
    .deleteEdge(edge.zuid),
  ])
  #expect(await graph.getNode(a.zuid) == renamed)
  #expect(await graph.getEdge(edge.zuid) == nil)
}

@Test func applyMutatingBatchRollsBackUpdatesAndDeletes() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  let renamed = Node(
    zuid: a.zuid,
    labels: ["Changed"],
    summary: "new",
    lemmas: "",
    data: [:],
  )
  let missing = makeEdge(type: "passage", from: a, to: b)
  await #expect(throws: GraphError.edgeNotFound(missing.zuid)) {
    try await graph.apply([
      .updateNode(renamed),
      .deleteEdge(edge.zuid),
      .deleteEdge(missing.zuid),
    ])
  }
  #expect(await graph.getNode(a.zuid) == a)
  #expect(await graph.getEdge(edge.zuid) == edge)
}

@Test func updateEdgeChangesType() async throws {
  let graph = InMemoryGraph()
  let a = makeNode()
  let b = makeNode()
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  let edge = makeEdge(type: "passage", from: a, to: b)
  _ = try await graph.createEdge(edge)

  let retyped = Edge(
    zuid: edge.zuid,
    type: "mainProject",
    fromZUID: a.zuid,
    toZUID: b.zuid,
  )
  #expect(try await graph.updateEdge(retyped) == retyped)
  #expect(await graph.edges(from: a.zuid, type: "passage", direction: .outgoing) == [])
  #expect(await graph.edges(from: a.zuid, type: "mainProject", direction: .outgoing)
    == [retyped])
}

@Test func deleteNodeThrowsForMissingNode() async {
  let graph = InMemoryGraph()
  let node = makeNode()
  await #expect(throws: GraphError.nodeNotFound(node.zuid)) {
    try await graph.deleteNode(node.zuid)
  }
}

// MARK: - GraphSnapshot

@Test func graphJSONRoundTripsThroughJSON() async throws {
  let graph = InMemoryGraph()
  let a = makeNode(name: "Alice", labels: ["Person"])
  let b = makeNode(name: "Bob", labels: ["Person"])
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  _ = try await graph.createEdge(makeEdge(type: "mother", from: a, to: b))

  let json = try JSONEncoder().encode(await GraphSnapshot.fromGraph(graph))
  let decoded = try JSONDecoder().decode(GraphSnapshot.self, from: json)

  let restored = try await decoded.toGraph()
  #expect(await GraphSnapshot.fromGraph(restored).nodes == decoded.nodes)
  #expect(await GraphSnapshot.fromGraph(restored).edges == decoded.edges)
  #expect(await restored.getNode(a.zuid) == a)
}

/// A node with no `data` key decodes with an empty map.
@Test func nodeWithoutDataDecodesAsEmptyMap() throws {
  let text = """
  {"zuid":"07XYzhBevNmAi0DdYDTzjL","nodes":[{"zuid":"07XYzhBevNmAi0DdYDTzjL","labels":["Home"],"name":"Home","summary":"","lemmas":" home "}],"edges":[]}
  """
  let decoded = try GraphSnapshot.fromString(text)
  #expect(decoded.nodes.first?.data == [:])
}

/// Loads `graph/samples/md-outline.json` from the repo root and checks that it
/// survives `toGraph()` and `fromGraph()` with every node and edge intact.
/// `slug` is not compared: `Node.encode` does not write it, so it is dropped.
@Test func outlineSampleRoundTrips() async throws {
  let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // VACoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // VACore
    .deletingLastPathComponent() // repo root
    .appendingPathComponent("graph/samples/md-outline.json")
  let original = try GraphSnapshot.fromString(String(contentsOf: url, encoding: .utf8))

  let restored = try await original.toGraph()
  let exported = await GraphSnapshot.fromGraph(restored)

  let originalNodes = original.nodes.sorted { $0.zuid < $1.zuid }
  #expect(exported.nodes.count == originalNodes.count)
  #expect(exported.edges == original.edges.sorted { $0.zuid < $1.zuid })
  for (before, after) in zip(originalNodes, exported.nodes) {
    #expect(after.zuid == before.zuid)
    #expect(after.labels == before.labels)
    #expect(after.name == before.name)
    #expect(after.summary == before.summary)
    #expect(after.lemmas == before.lemmas)
    #expect(after.data == before.data)
  }
}

@Test func toGraphRejectsDanglingEdge() async throws {
  let a = makeNode()
  let missing = makeNode()
  let dangling = GraphSnapshot(
    zuid: testZuid,
    nodes: [a],
    edges: [makeEdge(type: "passage", from: a, to: missing)],
  )

  await #expect(throws: GraphError.endpointNotFound(missing.zuid)) {
    try await dangling.toGraph()
  }
}

@Test func createSlugUsesPrefixAndKebabName() {
  let zuid = ZUID()
  let prefix = String(zuid.text.prefix(6))
  let named = Node(
    zuid: zuid,
    labels: [],
    name: "Tomato soup, Café!",
    summary: "",
    lemmas: "",
    data: [:],
  )
  #expect(named.createSlug() == "\(prefix)-tomato-soup-cafe")

  let blank = Node(
    zuid: zuid,
    labels: [],
    summary: "",
    lemmas: "",
    data: [:],
  )
  #expect(blank.createSlug() == prefix)

  let many = Node(
    zuid: zuid,
    labels: [],
    name: "one two three four five",
    summary: "",
    lemmas: "",
    data: [:],
  )
  #expect(many.createSlug() == "\(prefix)-one-two-three-four")

  let long = Node(
    zuid: zuid,
    labels: [],
    name: String(repeating: "a", count: 70),
    summary: "",
    lemmas: "",
    data: [:],
  )
  #expect(long.createSlug() == "\(prefix)-\(String(repeating: "a", count: 64))")

  let summaryOnly = Node(
    zuid: zuid,
    labels: [],
    name: "  ",
    summary: "Tomato soup recipe",
    lemmas: "",
    data: [:],
  )
  #expect(summaryOnly.createSlug() == "\(prefix)-tomato-soup-recipe")
}

@Test func toStringRoundTripsThroughFromString() async throws {
  let graph = InMemoryGraph()
  let a = makeNode(labels: ["Person"])
  let b = makeNode(labels: ["Person"])
  _ = try await graph.createNode(a)
  _ = try await graph.createNode(b)
  _ = try await graph.createEdge(makeEdge(type: "mother", from: a, to: b))

  let text = try await GraphSnapshot.fromGraph(graph).toString()
  let decoded = try GraphSnapshot.fromString(text)
  #expect(try decoded.toString() == text)

  let restored = try await decoded.toGraph()
  #expect(await GraphSnapshot.fromGraph(restored).nodes == decoded.nodes)
  #expect(await GraphSnapshot.fromGraph(restored).edges == decoded.edges)
}

@Test func toStringIgnoresArrayOrder() throws {
  let a = makeNode()
  let b = makeNode()
  let edge = makeEdge(type: "passage", from: a, to: b)
  let sorted = GraphSnapshot(zuid: testZuid, nodes: [a, b], edges: [edge])
  let reversed = GraphSnapshot(zuid: testZuid, nodes: [b, a], edges: [edge])

  #expect(try sorted.toString() == reversed.toString())
}

@Test func toStringIsTwoSpaceIndentedWithoutEscapedSlashes() throws {
  let node = Node(
    zuid: ZUID(),
    labels: [],
    summary: "",
    lemmas: "",
    data: ["contentRef": .string("a/b")],
  )
  let text = try GraphSnapshot(zuid: testZuid, nodes: [node], edges: []).toString()

  #expect(text.contains("\n  \"edges\": [],\n"))
  #expect(text.contains("\"contentRef\": \"a/b\""))
  #expect(!text.contains("\\/"))
}

@Test func graphJSONEncodingIsByteStable() throws {
  let zuid = ZUID()
  let first = Node(
    zuid: zuid,
    labels: ["Person", "Contact"],
    summary: "",
    lemmas: "",
    data: ["x": .number(1), "y": .string("s"), "a": .bool(true)],
  )
  let second = Node(
    zuid: zuid,
    labels: ["Contact", "Person"],
    summary: "",
    lemmas: "",
    data: ["a": .bool(true), "y": .string("s"), "x": .number(1)],
  )
  let a = try GraphSnapshot(zuid: testZuid, nodes: [first], edges: []).toString()
  let b = try GraphSnapshot(zuid: testZuid, nodes: [second], edges: []).toString()

  #expect(a == b)
  let contact = try #require(a.range(of: "\"Contact\""))
  let person = try #require(a.range(of: "\"Person\""))
  #expect(contact.lowerBound < person.lowerBound)
  let keyA = try #require(a.range(of: "\"a\": true"))
  let keyX = try #require(a.range(of: "\"x\": 1"))
  #expect(keyA.lowerBound < keyX.lowerBound)
}

// MARK: - TBD: Bulk tests

// Known gaps, accepted for now. Tracked here so the gaps stay visible in test output.

@Test(.disabled("TBD: Bulk tests"))
func bulkTestsPlaceholder() {}

/// A fixed snapshot zuid, so equal content gives equal text.
private let testZuid = ZUID()
