import Foundation
import Testing
@testable import VACore

private let schemaURI = TreeGraph.schemaURI

/// Every node of the graph, in ascending zuid order.
private func allNodes(_ graph: InMemoryGraph) async throws -> [Node] {
  let everything = try PredicateGraph(GraphSnapshot(
    zuid: ZUID.create(),
    nodes: [Node(
      zuid: ZUID.create(),
      labels: ["Predicate.true"],
      summary: "",
      lemmas: "",
      data: [:],
    )],
    edges: [],
  ))
  return try await graph.findNodes(filter: everything, options: nil)
}

private func treeJSON(_ root: String, edgeType: String = "passage") -> String {
  #"""
{
  "type": "\#(schemaURI)",
  "edgeType": "\#(edgeType)",
  "root": \#(root)
}
"""#
}

@Test func parsesMinimalTree() throws {
  let text = treeJSON("""
    { "labels": ["Recipe"], "name": "Pancakes" }
    """)
  let tree = try TreeGraph.fromJSON(text)
  #expect(tree.edgeType == "passage")
  #expect(tree.root.labels == ["Recipe"])
  #expect(tree.root.name == "Pancakes")
  #expect(tree.root.children == [])
}

@Test func parsesNestedTree() throws {
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour", "data": { "quantity": "150g" } },
        { "labels": ["Ingredient"], "name": "Salt" }
      ]
    }
    """)
  let tree = try TreeGraph.fromJSON(text)
  #expect(tree.root.children.count == 2)
  #expect(tree.root.children[0].data["quantity"] == .string("150g"))
  #expect(tree.root.children[1].name == "Salt")
}

@Test func roundTripIsStable() throws {
  let text = treeJSON("""
    {
      "labels": ["Recipe", "Markdown"],
      "name": "Ghee Pancakes",
      "summary": "Decadently fluffy",
      "lemmas": "ghee pancakes",
      "data": { "contentRef": "graph/tree/pancakes.json" },
      "children": [
        { "labels": ["Ingredient"], "name": "Flour", "data": { "quantity": "150g" } },
        { "labels": ["Ingredient"], "name": "Salt" }
      ]
    }
    """)
  let first = try TreeGraph.fromJSON(text)
  let canonical = try first.toJSON()
  let second = try TreeGraph.fromJSON(canonical)
  #expect(second == first)
  #expect(try second.toJSON() == canonical)
}

@Test func toJSONSortsKeysAndOmitsEmptyFields() throws {
  let text = treeJSON("""
    { "labels": ["Recipe"], "name": "Pancakes" }
    """)
  let tree = try TreeGraph.fromJSON(text)
  let canonical = try tree.toJSON()
  #expect(canonical.contains("\"labels\": [\n      \"Recipe\"\n    ]"))
  #expect(!canonical.contains("summary"))
  #expect(!canonical.contains("children"))
}

@Test func rejectsWrongType() {
  let text = #"""
    { "type": "https://example.com/something-else", "edgeType": "passage",
      "root": { "labels": ["Recipe"] } }
    """#
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected unsupportedType")
  } catch TreeGraphError.unsupportedType(let type) {
    #expect(type == "https://example.com/something-else")
  } catch {
    Issue.record("expected unsupportedType, got \(error)")
  }
}

@Test func rejectsMissingType() {
  let text = """
    { "edgeType": "passage", "root": { "labels": ["Recipe"] } }
    """
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected unsupportedType")
  } catch TreeGraphError.unsupportedType(let type) {
    #expect(type == "missing")
  } catch {
    Issue.record("expected unsupportedType, got \(error)")
  }
}

@Test func rejectsMalformedJSON() {
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON("not json") }
}

@Test func rejectsMissingEdgeType() {
  let text = """
    { "type": "\(schemaURI)", "root": { "labels": ["Recipe"] } }
    """
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected invalidEdgeType")
  } catch TreeGraphError.invalidEdgeType {
    // expected
  } catch {
    Issue.record("expected invalidEdgeType, got \(error)")
  }
}

@Test func rejectsMissingRoot() {
  let text = """
    { "type": "\(schemaURI)", "edgeType": "passage" }
    """
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected missingRoot")
  } catch TreeGraphError.missingRoot {
    // expected
  } catch {
    Issue.record("expected missingRoot, got \(error)")
  }
}

@Test func rejectsExtraKey() {
  let text = """
    { "type": "\(schemaURI)", "edgeType": "passage", "root": { "labels": ["Recipe"], "bogus": 1 } }
    """
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected unknownKey")
  } catch TreeGraphError.unknownKey(let key, let path) {
    #expect(key == "bogus")
    #expect(path == "root")
  } catch {
    Issue.record("expected unknownKey, got \(error)")
  }
}

@Test func rejectsEmptyLabels() {
  let text = treeJSON(#"{ "labels": [] }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsMissingLabels() {
  let text = treeJSON(#"{ "name": "Pancakes" }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsNonArrayChildren() {
  let text = treeJSON(#"{ "labels": ["Recipe"], "children": "nope" }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsNonObjectChild() {
  let text = treeJSON(#"{ "labels": ["Recipe"], "children": [ "nope" ] }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsNonObjectData() {
  let text = treeJSON(#"{ "labels": ["Recipe"], "data": [1, 2] }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsInvalidZUID() {
  let text = treeJSON(#"{ "labels": ["Recipe"], "zuid": "not-a-zuid" }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func rejectsNonStringName() {
  let text = treeJSON(#"{ "labels": ["Recipe"], "name": 42 }"#)
  #expect(throws: TreeGraphError.self) { try TreeGraph.fromJSON(text) }
}

@Test func ingestsPancakesSample() async throws {
  // #filePath is VACore/Tests/VACoreTests/TreeGraphTests.swift; the repo
  // root is four levels up.
  let repo = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let url = repo.appendingPathComponent("graph/tree/pancakes.json")
  let text = try String(contentsOf: url, encoding: .utf8)

  let tree = try TreeGraph.fromJSON(text)
  let graph = try await TreeGraphIngester().ingest(tree)

  #expect(tree.edgeType == "requires")
  let nodes = try await allNodes(graph)
  #expect(nodes.count == 9)
  let root = nodes[0]
  #expect(root.name == "Ghee Pancakes")
  #expect(root.labels == ["Recipe"])
  let edges = try await graph.edges(from: root.zuid, type: nil, direction: .outgoing)
  #expect(edges.count == 8)
  #expect(Set(edges.map(\.type)) == ["requires"])
}

@Test func ingestsWithSuppliedZUID() async throws {
  let zuid = try ZUID.fromString("07XVqRcQLUcCOE_QJgB7Sw")
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "zuid": "\(zuid.text)",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour" }
      ]
    }
    """)
  let graph = try await TreeGraphIngester().ingest(try TreeGraph.fromJSON(text))
  let root = try await graph.getNode(zuid)
  #expect(root?.name == "Pancakes")
  let nodes = try await allNodes(graph)
  #expect(nodes.count == 2)
  #expect(nodes[1].name == "Flour")
}

@Test func ingestIsAllOrNothing() async throws {
  // A duplicated supplied ZUID: the second node fails to store, so the batch
  // is discarded entirely.
  let zuid = try ZUID.fromString("07XVqRcQLUcCOE_QJgB7Sw")
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "zuid": "\(zuid.text)",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour", "zuid": "\(zuid.text)" }
      ]
    }
    """)
  await #expect(throws: GraphError.self) {
    _ = try await TreeGraphIngester().ingest(try TreeGraph.fromJSON(text))
  }
}

@Test func ingestCreatesFreshZUIDsInDocumentOrder() async throws {
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour" },
        { "labels": ["Ingredient"], "name": "Salt" }
      ]
    }
    """)
  let graph = try await TreeGraphIngester().ingest(try TreeGraph.fromJSON(text))
  let nodes = try await allNodes(graph)
  #expect(nodes.count == 3)
  #expect(nodes[0].name == "Pancakes")
  #expect(nodes[1].name == "Flour")
  #expect(nodes[2].name == "Salt")
}

@Test func ingestsPerNodeEdgeTypeOverridesDocumentLevel() async throws {
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "edgeType": "overrides",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour" },
        { "labels": ["Ingredient"], "name": "Salt", "edgeType": "mid",
          "children": [
            { "labels": ["Ingredient"], "name": "Pinch" }
          ]
        }
      ]
    }
    """)
  let graph = try await TreeGraphIngester().ingest(try TreeGraph.fromJSON(text))
  let nodes = try await allNodes(graph)
  let root = nodes[0]
  let salt = nodes[2]

  let rootEdges = try await graph.edges(from: root.zuid, type: nil, direction: .outgoing)
  #expect(rootEdges.count == 2)
  #expect(Set(rootEdges.map(\.type)) == ["overrides"])

  let saltEdges = try await graph.edges(from: salt.zuid, type: nil, direction: .outgoing)
  #expect(saltEdges.count == 1)
  #expect(Set(saltEdges.map(\.type)) == ["mid"])
}

@Test func ingestsNearestAncestorWins() async throws {
  // Root overrides, intermediate overrides, grandchild inherits "mid".
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "edgeType": "root-edge",
      "children": [
        { "labels": ["Ingredient"], "name": "Salt", "edgeType": "mid-edge",
          "children": [
            { "labels": ["Ingredient"], "name": "Pinch" }
          ]
        }
      ]
    }
    """)
  let graph = try await TreeGraphIngester().ingest(try TreeGraph.fromJSON(text))
  let nodes = try await allNodes(graph)
  let root = nodes[0]
  let salt = nodes[1]

  let rootEdges = try await graph.edges(from: root.zuid, type: nil, direction: .outgoing)
  #expect(Set(rootEdges.map(\.type)) == ["root-edge"])
  let saltEdges = try await graph.edges(from: salt.zuid, type: nil, direction: .outgoing)
  #expect(Set(saltEdges.map(\.type)) == ["mid-edge"])
}

@Test func toJSONOmitsRedundantEdgeType() throws {
  // The root's own edgeType re-states the document-level default: omitted.
  // The flour child's genuine override is written.
  let text = treeJSON("""
    {
      "labels": ["Recipe"],
      "name": "Pancakes",
      "edgeType": "passage",
      "children": [
        { "labels": ["Ingredient"], "name": "Flour", "edgeType": "overrides" }
      ]
    }
    """)
  let tree = try TreeGraph.fromJSON(text)
  let canonical = try tree.toJSON()
  // The document-level edgeType is the only "passage"; the root prop is omitted.
  #expect(canonical.components(separatedBy: "passage").count - 1 == 1)
  #expect(canonical.contains("\"edgeType\": \"overrides\""))
  let second = try TreeGraph.fromJSON(canonical)
  #expect(second == tree)
}

@Test func rejectsEmptyNodeEdgeType() {
  let text = treeJSON("""
    { "labels": ["Recipe"], "edgeType": "" }
    """)
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected invalidEdgeType")
  } catch TreeGraphError.invalidEdgeType {
    // expected
  } catch {
    Issue.record("expected invalidEdgeType, got \\(error)")
  }
}

@Test func rejectsNonStringNodeEdgeType() {
  let text = treeJSON("""
    { "labels": ["Recipe"], "edgeType": 42 }
    """)
  do {
    _ = try TreeGraph.fromJSON(text)
    Issue.record("expected invalidEdgeType")
  } catch TreeGraphError.invalidEdgeType {
    // expected
  } catch {
    Issue.record("expected invalidEdgeType, got \\(error)")
  }
}
