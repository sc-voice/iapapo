---
author: "(none)"
collection: world
description: "(none)"
slug: "07XHfd-Application-Graph-Model"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-11-28
zuid: 07XHfdyGbLBBBkNSYua7mC
---

# Application Graph Model

## Overview

The graph model is the contract; any graph DB is the backend. The app works exclusively against the graph model — nodes and edges — and plugs in SQLite today, Neo4j/Memgraph/ArangoDB later.

### Domain Models

The graph represents a collection of entities and their connections. The model is designed to be implementation-agnostic, providing a clean mathematical abstraction that maps naturally to industry-standard graph databases like Neo4j.

#### Node

The fundamental unit of the graph.

- **zuid**: `ZUID` (The immutable, globally unique identifier. Inherently contains the creation timestamp).
- **labels**: `Set<String>` (The roles the node plays, e.g., `[:Person, :Contact]`).
- **project_zuid**: `ZUID` (The project scope/boundary).
- **slug**: `String` (A stable, human-readable handle derived from the ZUID prefix and a title).
- **data**: `[String: Any]` (A JSON-compatible map for all other attributes, including `name`, `summary`, and temporal attributes like `updated_at`).

#### Edge

A connection between two nodes.

- **zuid**: `ZUID` (The immutable, globally unique identifier).
- **type**: `String` (The semantic role of the connection, e.g., `[:CONTAINS]`).
- **from_zuid**: `ZUID` (The source node).
- **to_zuid**: `ZUID?` (The target node; `nil` denotes an `Unknown` endpoint).
- **data**: `[String: Any]?` (A JSON-compatible map for connection metadata).

### Implementation Notes: Neo4j Mapping

- **Identity**: Implementations must use the `zuid` as a property on nodes and edges to ensure global identity across distributed stores.
- **Labels**: Node `labels` map directly to Neo4j labels.
- **Edges**: An `Edge` maps to a Neo4j relationship. To support `to_zuid == nil`, implementations must use a **Sentinel Node** (a node with an `Unknown` label) to maintain graph topology.
- **Atomicity**: Implementations should prefer batch/transactional operations to ensure node/edge creation is atomic.

### Endpoint states

An edge endpoint (`from_zuid` or `to_zuid`) is in one of three states. They must stay distinct.

- **Known.** The endpoint ZUID resolves to a stored node.
- **Unknown.** The endpoint is `nil`: a real but unidentified node, such as "I do not know who my father is." The edge and its data are meaningful. The edge's own ZUID identifies it, so it can be updated when the endpoint becomes known.
- **Not loaded.** The endpoint ZUID is set, but the node is not in the workpiece. This is a boundary edge. It can be reattached by ZUID.

Rules:
- `nil` never means "not loaded." Write-back never fills in or deletes an edge because its endpoint is `nil`.
- Traversal skips unknown endpoints by default.
- SQLite: `from_zuid` and `to_zuid` are nullable. Foreign keys are not enforced on NULL.
- Neo4j: a relationship needs endpoints, so unknown is stored as a sentinel node with an `Unknown` label. The adapter translates between `nil` and that node.
- Unknown endpoints are not unique under `(from_zuid, to_zuid, type)`, because SQL treats NULLs as distinct. Duplicate unknown edges are allowed.

### API (GraphStore Protocol)

The `GraphStore` is the abstract interface for all graph operations. It is designed to be implementation-agnostic, allowing for a suite of compliance tests to validate any implementation (SQLite, Relate, Neo4j, etc.).

```swift
protocol GraphStore {
    // Node Operations
    func createNode(_ node: Node) async throws -> Node
    func getNode(_ zuid: ZUID) async throws -> Node?
    func updateNode(_ node: Node) async throws -> Node
    func deleteNode(_ zuid: ZUID) async throws

    // Edge Operations
    func createEdge(_ edge: Edge) async throws -> Edge
    func getEdge(_ zuid: ZUID) async throws -> Edge?
    func deleteEdge(_ zuid: ZUID) async throws

    // Traversal & Query
    func edges(from zuid: ZUID, type: String?, direction: Direction) async throws -> [Edge]
    func findNodes(byLabel label: String, project: ZUID?) async throws -> [Node]
    func findByProject(_ project: ZUID) async throws -> [Node]
    func fullTextSearch(_ query: String, project: ZUID?) async throws -> [Node]
}

enum Direction {
    case outgoing
    case incoming
    case undirected
}
```

The API is the abstraction — the operations on the data store. The app works exclusively against the API; the engine is pluggable.

### Storage (SQLite)

Application uses SQLite for its proven utility and stable implementation.

```sql
CREATE TABLE nodes (
  zuid TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  name_lemma TEXT,
  project_zuid TEXT NOT NULL,
  data TEXT NOT NULL  -- JSON: exact name, tags, project, and the rest
);
CREATE INDEX idx_nodes_type ON nodes(type);
CREATE INDEX idx_nodes_name_lemma ON nodes(name_lemma);
CREATE INDEX idx_nodes_project ON nodes(project_zuid);

CREATE TABLE tags (
  zuid TEXT NOT NULL,
  tag_lemma TEXT NOT NULL,
  FOREIGN KEY (zuid) REFERENCES nodes(zuid)
);
CREATE INDEX idx_tags_lemma ON tags(tag_lemma);
CREATE INDEX idx_tags_zuid ON tags(zuid);

CREATE TABLE edges (
  zuid TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  from_zuid TEXT NOT NULL,
  to_zuid TEXT,          -- Nullable for Unknown endpoints
  data TEXT,             -- JSON, optional
  FOREIGN KEY (from_zuid) REFERENCES nodes(zuid),
  FOREIGN KEY (to_zuid) REFERENCES nodes(zuid)
);
CREATE INDEX idx_edges_from ON edges(from_zuid);
CREATE INDEX idx_edges_to ON edges(to_zuid);
CREATE INDEX idx_edges_type ON edges(type);
```

### Framing

- The workbench holds a workpiece: a graph derived from a world graph, crafted into a result graph that rejoins the world.
- The graph is a form — a useful approximation of the world, not the world itself.
- A transcript is one projection of the graph — the nodes ordered by ZUID. The graph is the memory; the transcript is one view.

### Tags and search — resolution

- **Relevance metric: simple weighted match** — `name_lemma` (exact) = 3, `tag_lemma` (tag lookup) = 2, lemmatized token = 1. Sort by score descending.
- **The honest trio**: `name_lemma` (indexed, exact match) + tags table (tag lookup by lemmatized tag) + lemmatized tokens in `data` (search). Exact forms live in `data` — the user sees the exact word; the search uses the lemmatized form.

## References
(none)
