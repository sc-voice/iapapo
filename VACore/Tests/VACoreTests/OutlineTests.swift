import Foundation
import Testing
@testable import VACore

private func node(_ labels: Set<String> = []) -> Node {
  Node(zuid: ZUID(), labels: labels, summary: "", lemmas: "", data: [:])
}

private func link(_ graph: InMemoryGraph, from: Node, to: Node) async throws {
  _ = try await graph.createEdge(Edge(
    zuid: ZUID(),
    type: "contains",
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

  let tree = try await Outline.tree(root: root.zuid, edgeType: "contains", in: graph)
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

  let tree = try await Outline.tree(root: a.zuid, edgeType: "contains", in: graph)
  #expect(paths(tree) == [[a.zuid], [a.zuid, b.zuid]])
  #expect(tree?.children?.first?.children == nil)
}

@Test func rootsAreNodesWithNoIncomingEdge() async throws {
  let graph = InMemoryGraph()
  let root = node()
  let child = node()
  for n in [root, child] { _ = try await graph.createNode(n) }
  try await link(graph, from: root, to: child)

  let roots = try await Outline.roots(edgeType: "contains", in: graph)
  #expect(roots.map(\.zuid) == [root.zuid])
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
