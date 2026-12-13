---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07Xb7O-findNodes-and-PredicateGraph"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-12
zuid: 07Xb7OlNvVeDZVQaq7pXvP
---

# findNodes(filter: any NodeFilter, options: FindNodesOptions?)

A single `findNodes` entry point that replaces the weak label-only query.

```swift
func findNodes(filter: any NodeFilter, options: FindNodesOptions?) async throws -> [Node]
```

## Design

The primitive is the **Graph** — the query encoded as nodes and edges. Everything else is a view over it:

- **`NodeFilter`** — the protocol, broad and unnarrowed: `matchesNode(dataNode: Node) -> Bool`, synchronous. No narrower definition: the restrictions that would narrow it (like the graph requirement for compilation) only apply to certain stores, and `InMemoryGraph` must evaluate any `NodeFilter`.
- **`PredicateGraph`** — the one concrete `NodeFilter`. It wraps a predicate tree stored as a `GraphSnapshot`, validated once when built. It has dual purpose:
  - In-memory: `matchesNode(dataNode:)` evaluates the tree held by the snapshot — no graph access, so it stays synchronous.
  - Compilation: the store compiles the same tree to SQL or Cypher — but only when the filter is a `PredicateGraph`. Any other filter is refused (the store throws).
- As with all Graph instances, the predicate graph is displayable in the Outline with its primary edge type (i.e., "predicate")

Labels: one namespace, one subtype per predicate kind — `Predicate.and`, `Predicate.or`, `Predicate.not`, `Predicate.true`, `Predicate.false`, `Predicate.compare`. A `Predicate.compare` node carries `data`: `field` (a field name), `op` (a comparison operator name), `value` (a `JSONValue`), and `key` (the data key, only for the `data` field). The root is identified by having no incoming `predicate` edge. Labels are namespaced by convention — a dot, then a lower-case subtype (`Passage.heading`, `Predicate.and`); the store does not interpret the dot.

This is the Apple `NSPredicate` pattern, extended by persistence: a typed tree that evaluates locally and compiles to a query language — stored as a graph.

## Construction

- `static func make(graph: InMemoryGraph) async throws -> PredicateGraph` — snapshots the live graph with `GraphSnapshot.fromGraph`, then validates. Rejects a malformed tree (no root, cycle, bad arity, unknown label or field) with an error. Takes `InMemoryGraph` until `Graph` gains a snapshot method; see "Factory input" below.
- `init(_ predicates: GraphSnapshot) throws` — the same validation for a snapshot loaded from a file or built in tests. Synchronous.
- Validation builds a child index once, so `matchesNode` does not search the snapshot per node.

## Validation

`PredicateGraph.init(_:)` checks these rules, in this order. The first failure throws `PredicateGraphError.invalid(node:reason:)`.

1. **Duplicate node zuid:** two nodes share a zuid. Reported against the duplicate.
2. **Edge type:** every edge must have type `predicate`. Reported against the edge's start node.
3. **Dangling edge:** an edge's start or end node is missing. Reported against the missing node.
4. **Single parent:** a node has at most one incoming `predicate` edge. Reported against the child.
5. **Root:** exactly one node has no parent.
   - No nodes at all: reported against the snapshot's zuid, reason `empty graph`.
   - Nodes but no root: a cycle exists. Reported against a node on the cycle, reason `cycle: no root`.
   - More than one root: reported against the second root, reason `more than one root`.
6. **Label:** a node carries exactly one `Predicate.*` label. Other labels on it are ignored.
7. **Arity:** `Predicate.and` and `Predicate.or` have at least one child. `Predicate.not` has exactly one. `Predicate.compare`, `Predicate.true`, and `Predicate.false` have none.
8. **Compare fields:**
   - `field` is one of `zuid`, `labels`, `name`, `summary`, `lemmas`, `data`.
   - `op` is one of `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `contains`.
   - `value` is present.
   - `data` requires a non-empty `key`.
   - `labels` allows only `contains`, with a string value.
9. **Reachability:** every node is reachable from the root. An unreachable node is reported as not reachable from the root. Because each node has one parent, any cycle not reachable from the root is caught here.

A `Predicate.true` or `Predicate.false` node is a constant: no children, no `data`. It matches every node (`true`) or none (`false`). This is the "all nodes" filter. `Outline.oldest(in:)` uses it to find the lowest-zuid node when no home node exists.

## Evaluation (InMemoryGraph)

- `InMemoryGraph` calls `matchesNode(dataNode:)` for each of its nodes; collect matches; sort ascending by `zuid`; return `prefix(limit)`.
- Three-valued logic, as SQL and Cypher: a comparison on a `data` key that a node lacks is unknown, not false; a node matches only when the whole tree is true, so `not` of an unknown comparison does not match. The in-memory store uses the same rule.
- Null: `= null` is never true, in SQL and Cypher alike. An explicit is-null operator is a follow-up, not part of this decision.
- Mismatched types: comparing values of different types is unknown, so it does not match, and so does `not` of it.
- `contains`: substring matching for strings and membership for `labels`. `contains` on numbers is unknown.
- Labels field: only `contains` is allowed, and its value must be a string.
- The tree does not rank. Ranking stays caller-side.

## Compilation (stores)

Not started. When a store compiles a `PredicateGraph`, the filter must be a `PredicateGraph`, otherwise the store throws.

- `GraphStoreSQLite`: walk the graph; `Predicate.and` / `or` / `not` → `AND` / `OR` / `NOT`; `Predicate.compare` → `field op value`. `contains` on `labels` is membership, which is string-only in SQL — compile it as a separate form.
- Relate (deferred): the graph compiles to Cypher — same shape as the document-tree trial (`MATCH` / `WHERE`). `contains` on `labels` compiles as a separate form there too.

## FindNodesOptions

```swift
public struct FindNodesOptions: Codable, Sendable {
  public let limit: Int?  // nil = all
}
```

- Ordering is ascending `zuid`, independent of options. `limit` keeps the first N in that order.
- `nil` means no limit. Zero returns an empty result, as SQL and Cypher both do. A negative limit throws an error from `findNodes`, so the SQL store does not depend on SQLite's treatment of negative limits, and the Cypher store matches. Swift's `prefix` traps on a negative count, so the check comes before it.

## Outline migration (done)

`Outline.oldest(in:)` and `Outline.homeRoot(label:in:)` call `findNodes` with a `PredicateGraph`, not a legacy label query. `Outline.roots` has been removed:

- **Oldest node:** a `Predicate.true` constant node with `FindNodesOptions(limit: 1)`. The sidebar uses it when no home node exists. Any node can root a tree, and `tree(root:)` stops at cycles, so no incoming-edge scan is needed.
- **Home root:** a `Predicate.compare` on `labels` with `op: contains` and the home label as `value`, with `FindNodesOptions(limit: 1)` — the oldest match, since `findNodes` returns ascending zuid order.

## Decisions

- **Missing values:** a comparison on a `data` key that a node lacks is unknown, not false, following SQL and Cypher three-valued logic. A node matches only when the whole predicate is true, so `not` of an unknown comparison does not match. The in-memory store uses the same rule.
- **Null:** `= null` is never true, in SQL and Cypher alike. An explicit is-null operator is a follow-up, not part of this decision.
- **Errors:** `PredicateGraph` construction throws one case, `invalid(node: ZUID, reason: String)`, which names the failing node and gives a reason. Split it into specific cases only when a caller needs to branch on them.
- **Field names:** a fixed set: `zuid`, `labels`, `name`, `summary`, `lemmas`, and `data` with a key. Construction rejects any other field name. Each `data` key is free-form, so only the `data` field name is fixed.
- **Operator names:** `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `contains`. Symbols such as `=` are not stored. `contains` is substring matching for strings and membership for `labels`. `contains` is string-only in SQL and Cypher, so `labels` membership is compiled as a separate form in those stores.
- **Limit:** `nil` means no limit. Zero returns an empty result, as SQL and Cypher both do. A negative limit throws an error from `findNodes`, so the SQL store does not depend on SQLite's treatment of negative limits, and the Cypher store matches. Swift's `prefix` traps on a negative count, so the check comes before it.
- **Data key encoding:** a `compare` on `data` names its key in a separate `key` entry, next to `field`, `op`, and `value`. `field` is `data` and `key` is the key name. An empty-string key is rejected.
- **Factory input:** `make(graph:)` takes an `InMemoryGraph`, not `any Graph`. `GraphSnapshot.fromGraph` reads `contents()`, which is internal and not on the `Graph` protocol. A general `Graph` needs a snapshot method on the protocol first; until that lands, keep the narrow type.
- **Mismatched types:** comparing values of different types is unknown, so it does not match, and so does `not` of it. `Double` numbers mean `1.0 == 1`, which is fine for JSON semantics.
- **`contains` on numbers:** unknown. `contains` applies to strings, and to `labels` as membership.
- **Labels field:** only `contains` is allowed, and its value must be a string.
- **Graph-level errors:** an empty graph reports the snapshot's zuid, reason `empty graph`. A cycle with no root reports a node on the cycle, reason `cycle: no root`. More than one root reports the second root. An unreachable node reports the first unreachable node.
- **Edges:** only `predicate` edges are allowed. A `PredicateGraph` is a standalone graph, not a filter inside a larger app graph.
- **Node labels:** a predicate node must carry exactly one `Predicate.*` label. Other labels on it are ignored — deliberate, not an oversight.
- **Children order:** children are ordered by the zuid of their `predicate` edge. The result does not depend on that order. For SQL/Cypher compilation, order matters for readability and layout, so the compilation pass should preserve it deliberately.
- **Cycle detection:** any cycle reachable from the root forces some node to carry two parents (rejected); a cycle unreachable from the root is an orphan (rejected); a cycle with no root trips the "no root" guard; a self-loop is caught the same way. After validation the tree is finite and acyclic, so the `truth` recursion terminates.

## Open questions

- Typed comparison values vs `JSONValue`.
- Nested `data` predicates (e.g. `data.address.city`) — out of scope for v1.

## fullTextSearch

`fullTextSearch` is out of scope for this design and may be deprecated. The tree does not rank; ranking stays caller-side.

## References

- doc/07XHfd-Application-Graph-Model.md — the Graph model and API contract.
- doc/07XZzo-NavigationSplitView-with-Outline.md — ordering is load-bearing for the outline; the outline renders graphs.
- doc/07XQ0b-Neo4j-Relate-GraphStore.md — Relate trial; Cypher compilation target.
