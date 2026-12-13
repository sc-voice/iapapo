import Foundation
import Testing
@testable import VACore

private func node(_ labels: Set<String> = []) -> Node {
  Node(zuid: ZUID(), labels: labels, summary: "", lemmas: "", data: [:])
}

private func link(
  _ graph: InMemoryGraph,
  from: Node,
  to: Node,
  type: String = "contains",
) async throws {
  _ = try await graph.createEdge(Edge(
    zuid: ZUID(),
    type: type,
    fromZUID: from.zuid,
    toZUID: to.zuid,
  ))
}

/// Every path in the tree, depth first.
private func paths(_ item: OutlineItem?) -> [[ZUID]] {
  guard let item else { return [] }
  return [item.path] + (item.children ?? []).flatMap { paths($0) }
}

@Test func outlineShowsMultiParentUnderEachParent() async throws {
  let graph = InMemoryGraph()
  let root = node(["Home"])
  let a = node()
  let b = node()
  let shared = node()
  for n in [root, a, b, shared] { _ = try await graph.createNode(n) }
  try await link(graph, from: root, to: a)
  try await link(graph, from: root, to: b)
  try await link(graph, from: a, to: shared)
  try await link(graph, from: b, to: shared)

  let tree = try await Outline.tree(root: root.zuid, edgeTypes: ["contains"], in: graph)
  let sharedPaths = paths(tree).filter { $0.last == shared.zuid }
  #expect(sharedPaths.count == 2)
  #expect(Set(sharedPaths).count == 2)
}

@Test func outlineCycleEndsAtAncestor() async throws {
  let graph = InMemoryGraph()
  let a = node()
  let b = node()
  for n in [a, b] { _ = try await graph.createNode(n) }
  try await link(graph, from: a, to: b)
  try await link(graph, from: b, to: a)

  let tree = try await Outline.tree(root: a.zuid, edgeTypes: ["contains"], in: graph)
  #expect(paths(tree) == [[a.zuid], [a.zuid, b.zuid]])
  #expect(tree?.children?.first?.children == nil)
}

@Test func homeRootIsOldestNodeWithLabel() async throws {
  let graph = InMemoryGraph()
  let newer = node(["Home"])
  let older = node(["Home"])
  // Insert the newer node first, so the answer cannot come from insertion order.
  _ = try await graph.createNode(newer)
  _ = try await graph.createNode(older)
  let oldest = min(newer.zuid, older.zuid)

  let found = try await Outline.homeRoot(label: "Home", in: graph)
  #expect(found?.zuid == oldest)
  #expect(try await Outline.homeRoot(label: "Missing", in: graph) == nil)
}

@Test func outlineFollowsPassageEdges() async throws {
  let graph = InMemoryGraph()
  let artifact = node(["Artifact"])
  let heading = node(["Passage.heading"])
  let block = node(["Passage.text"])
  for n in [artifact, heading, block] { _ = try await graph.createNode(n) }
  try await link(graph, from: artifact, to: heading, type: "passage")
  try await link(graph, from: heading, to: block, type: "passage")

  let tree = try await Outline.tree(root: artifact.zuid, edgeTypes: ["contains", "passage"], in: graph)
  #expect(paths(tree) == [[artifact.zuid], [artifact.zuid, heading.zuid], [artifact.zuid, heading.zuid, block.zuid]])
}

@Test func oldestIsLowestZuid() async throws {
  let graph = InMemoryGraph()
  let first = node()
  let second = node()
  for n in [second, first] { _ = try await graph.createNode(n) }
  #expect(try await Outline.oldest(in: graph)?.zuid == first.zuid)
  #expect(try await Outline.oldest(in: InMemoryGraph()) == nil)
}
