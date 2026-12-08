---
author: "(none)"
collection: world
description: "(none)"
slug: "07XHfd-Application-Graph-Model"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-11-30
zuid: 07XHfdyGbLBBBkNSYua7mC
---

# Application Graph Model

## Overview

The graph model is the contract; any graph DB is the backend. The app works exclusively against the graph model — nodes and edges — and plugs in SQLite today — the first implementation — with later backends (Neo4j/Memgraph/ArangoDB) possible. Relate (deep query) is deferred; see Storage.

### Domain Models

The graph represents a collection of entities and their connections. The model is designed to be implementation-agnostic, providing a clean mathematical abstraction that maps naturally to industry-standard graph databases like Neo4j.

#### Node

The fundamental unit of the graph.

- **zuid**: `ZUID` (The immutable, globally unique identifier. Inherently contains the creation timestamp).
- **labels**: `Set<String>` (The roles the node plays, e.g., `[:Person, :Contact]`).
- **slug**: `String` (A stable, human-readable handle derived from the ZUID prefix and a title; the prefix is extended at creation until the slug is unique within the graph DB; the initial prefix is 6 characters, extended by one per collision). A slug may also serve as an artifact's filename or URL path; nothing requires it.
- **summary**: `String` (A short, human-readable summary of the node. Stored in its own column; the store does not interpret it).
- **lemmas**: `String` (The space-padded lemma stream that node search matches against. Derived data, written by the caller; see [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md)).
- **data**: `[String: Any]` (A JSON-compatible map for all other attributes, including `name` and temporal attributes like `updated_at`).

The same shape, restated as a table (draft — open items marked in Open questions below):

| Property | Role | Notes / invariants |
|----------|------|--------------------|
| `zuid` | Identity | Immutable, globally unique, self-ordering (chronological). The only thing that identifies a node. Never changes. Bulk creation that bypasses the shared generator is described in the ZUID doc (§6, "Bulk ingestion"). |
| `labels` | Roles | Set of strings (e.g. `Person`, `Contact`). Case-sensitive, PascalCase by convention. Zero or more per node, shared across nodes, never unique. `Unknown` reserved for the sentinel endpoint — never set by the application. |
| `slug` | Handle | Stable, human-readable handle derived from the ZUID prefix and a title; the prefix is extended at creation until the slug is unique within the graph DB (initial prefix: 6 characters, extended by one per collision). Fixed at creation — never changes. Display and reference only — never identity. Indexed for lookup-by-handle (e.g. resolving a slug). Uniqueness is not a model invariant. |
| `summary` | Summary | Short, human-readable summary of the node. Stored in its own column. Caller-written; the store does not interpret it. |
| `lemmas` | Search stream | Derived, caller-written lemma stream. Specification: [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md). |
| `data` | Payload | JSON-compatible map for everything else. Convention: `name` (exact, user-visible), `updated_at`. Everything else lands here, untyped. |

Membership in a group is an edge from a member node to the group node: zero or more per node. A group is just a node carrying a label — there is no group property on Node. Edge types carry the semantic role of the connection — a membership edge may be typed e.g. `mainProject`.

Artifact nodes (`Markdown`, `SourceFile`, and others) carry these `data` convention fields: `contentRef` (where the content lives), `contentHash` (or version), and `stale` (true when the content has changed since it was derived). The store does not interpret them.

#### Edge

A connection between two nodes.

- **zuid**: `ZUID` (The immutable, globally unique identifier).
- **type**: `String` (The semantic role of the connection, e.g., `[:passage]`, `[:mainProject]`).
- **from_zuid**: `ZUID` (The source node).
- **to_zuid**: `ZUID` (The target node; an unknown endpoint is a sentinel node with the `Unknown` label).
- **data**: `[String: Any]?` (A JSON-compatible map for connection metadata).

### Implementation Notes: Neo4j Mapping

- **Identity**: Implementations must use the `zuid` as a property on nodes and edges to ensure global identity across distributed stores.
- **Labels**: Node `labels` map directly to Neo4j labels.
- **Edges**: An `Edge` maps to a Neo4j relationship. An unknown endpoint is stored as a **Sentinel Node** (a node with an `Unknown` label) to maintain graph topology.
- **Atomicity**: Implementations should prefer batch/transactional operations to ensure node/edge creation is atomic.

### Endpoint states

An edge endpoint (`from_zuid` or `to_zuid`) is in one of three states. They must stay distinct.

- **Known.** The endpoint ZUID resolves to a stored node.
- **Unknown.** The endpoint points at a sentinel node — a real but unidentified node, such as "I do not know who my father is." The edge and its data are meaningful. The edge's own ZUID identifies it, so it can be updated when the endpoint becomes known.
- **Not loaded.** The endpoint ZUID is set, but the node is not in the workgraph. This is a boundary edge. It can be reattached by ZUID.

Rules:
- Not loaded is a boundary state, not unknown. A boundary edge is reattached by ZUID; an unknown endpoint is a sentinel node.
- Write-back never fills in or deletes an edge because its endpoint is unknown.
- Traversal skips unknown endpoints by default.
- SQLite: `from_zuid` and `to_zuid` are NOT NULL. Foreign keys are enforced.
- Neo4j: a relationship needs endpoints, so an unknown endpoint is stored as a sentinel node with an `Unknown` label. Sentinel nodes are unknown and unique; their mechanics are an adapter concern.
- Duplicate unknown edges are allowed — each unknown endpoint is its own sentinel node, so distinct edges to distinct unknowns never collapse.

Sentinel mechanics — the `Unknown` label, sentinel-node creation, uniqueness, and traversal-skipping — only arise in the context of subgraph extraction (workgraph boundaries). They are deferred until that exists; the model keeps the states documented, but the first implementation does not implement them.

### API (GraphStore Protocol)

The `GraphStore` is the abstract interface for all graph operations. It is designed to be implementation-agnostic, allowing for a suite of compliance tests to validate any implementation (SQLite first; Relate/Neo4j later, if and when a deep-query or scale use case appears).

```swift
protocol GraphStore {
    // Node Operations
    func createNode(_ node: Node) async throws -> Node
    func getNode(_ zuid: ZUID) async throws -> Node?
    func getNode(bySlug slug: String) async throws -> Node?   // slug is indexed for lookup-by-handle
    func updateNode(_ node: Node) async throws -> Node
    func deleteNode(_ zuid: ZUID) async throws -> Node

    // Edge Operations
    func createEdge(_ edge: Edge) async throws -> Edge
    func updateEdge(_ edge: Edge) async throws -> Edge   // e.g. when an unknown endpoint becomes known
    func getEdge(_ zuid: ZUID) async throws -> Edge?
    func deleteEdge(_ zuid: ZUID) async throws -> Edge

    // Traversal & Query
    func edges(from zuid: ZUID, type: String?, direction: Direction) async throws -> [Edge]
    func countEdges(to zuid: ZUID, type: String?) async throws -> Int
    func findNodes(labels: LabelQuery, limit: Int?) async throws -> [Node]
    func fullTextSearch(_ query: String, labels: LabelQuery, limit: Int) async throws -> [Node]

    // Batch: all writes succeed or none do
    func apply(_ batch: [GraphWrite]) async throws
}

enum Direction {
    case outgoing
    case incoming
    case undirected
}

struct LabelQuery {
    let all: Set<String>    // node must carry every label here
    let none: Set<String>   // node must carry none of these
}

enum GraphWrite {
    case createNode(Node)
    case updateNode(Node)
    case createEdge(Edge)
    case updateEdge(Edge)
    case deleteEdge(ZUID)
}
```

The API is the abstraction — the operations on the data store. The app works exclusively against the API; the engine is pluggable.

Deletion returns the before-image: `deleteNode`/`deleteEdge` return the deleted node/edge, so the app's undo stack can replay it verbatim (the same `zuid`, `slug`, `labels`, `lemmas`, `data`). A deleted node takes its labels with it — labels are intrinsic to the node — but never its edges: edges are connections to other nodes, and are not deleted with a node.

A node with incoming `Proxy` or derived-from edges is not deleted by default. `deleteNode` refuses, so no proxy is left dangling and no derived artifact loses its sources. Removing such a node requires removing those incoming edges first, or a tombstone (open question).

### Storage (SQLite)

Application uses SQLite for its proven utility and stable implementation.

First implementation: **`GraphStoreSQLite`** — SQLite (SQL) — well-known behavior and suitability for sync. Relate (deep query) is deferred. Provenance chains, derived-document lookups, and hub ranking are multi-hop queries, and they are the likely first use case for deep query.

Effective for ad hoc graph queries on a smallish database of personal info: the composition of primitives (`findNodes` + `edges` + `getNode`) works and is right-sized at this scale; complex multi-hop patterns remain pattern-matching-by-hand, which is the honest scope limit of this choice.

```sql
CREATE TABLE nodes (
  zuid TEXT PRIMARY KEY,
  slug TEXT NOT NULL,
  summary TEXT NOT NULL,
  lemmas TEXT NOT NULL,   -- Space-padded lemmatized tokens for search
  data TEXT NOT NULL     -- JSON: exact name and the rest
);
CREATE INDEX idx_nodes_slug ON nodes(slug);
CREATE TABLE labels (
  zuid TEXT NOT NULL,
  label TEXT NOT NULL,
  FOREIGN KEY (zuid) REFERENCES nodes(zuid)
);
CREATE INDEX idx_labels_label ON labels(label);

CREATE TABLE edges (
  zuid TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  from_zuid TEXT NOT NULL,
  to_zuid TEXT NOT NULL,    -- Sentinel node for unknown endpoints
  data TEXT,             -- JSON, optional
  FOREIGN KEY (from_zuid) REFERENCES nodes(zuid),
  FOREIGN KEY (to_zuid) REFERENCES nodes(zuid)
);
CREATE INDEX idx_edges_from ON edges(from_zuid);
CREATE INDEX idx_edges_to ON edges(to_zuid);
CREATE INDEX idx_edges_type ON edges(type);
```

### Framing

- The workbench holds a workgraph: a graph derived from a world graph, crafted into a result graph that rejoins the world.
- The graph is a form — a useful approximation of the world, not the world itself.
- A transcript is one projection of the graph — the nodes ordered by ZUID. The graph is the memory; the transcript is one view.
- Undo is transient, scoped to the loaded workgraph: it tracks mutations within a workgraph session and does not persist beyond closing one or track across loading. The workgraph is the unit of undo; the world graph is not.

### Search — architecture

Node search matches a query against each node's `lemmas` column and ranks the results. The store holds and matches the column; the app computes it. The full specification (pipeline, caching, scoring, and known limits) is in [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md) and is not repeated here.

- The store never lemmatizes. Exact forms stay in `data`; `lemmas` is search-only.
- Edge-traversal search (e.g. "nodes connected to a USAF node by a `veteran` edge") is a composition of `findNodes`, `edges(from:type:direction:)`, and `getNode`, not part of `fullTextSearch`.
- Full-text indexes, label-match search, and richer ranking are deferred until a use case appears.
- Scoring and ranking are open questions, held in the lemmatizer doc — not decided here. See [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md).

### Open questions

- **Delete semantics** — what happens when a node with edges is deleted: refuse (delete edges first, then the node) or cascade, for nodes without incoming `Proxy` or derived-from edges. The refusal rule above covers nodes that have them. The intrinsic data (labels) is deleted with the node; edges are not. Whether a tombstone is needed for refused deletes is open.
- **Edge scope** — may an edge span groups, or must both endpoints share one?
- **Sync** — how a device workgraph reconciles with the world graph: conflict resolution, unknown-endpoint handling, deletion propagation. To be addressed once the UX prototype provides sufficient information about what needs to be sync'ed.
- **Deep query backend** — Relate (Cypher) is deferred. Provenance chains, documents derived from documents, and hub ranking are multi-hop, so this is the likely first trigger. Revisit once those queries are implemented on SQLite and the recursive SQL becomes hard to maintain. A pattern query like "find me veterans of the USMC called Bob" is the same shape of need.

## References
(none)
