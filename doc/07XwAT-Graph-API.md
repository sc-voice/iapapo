---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "Karl Lew"
collection: world
name: Graph API
summary: "Public API surface of the graph model in VACore (Graph.swift) — Node, Edge, GraphSnapshot, GraphError, Graph and GraphStore — with reference behavior from InMemoryGraph."
slug: "07XwAT-Graph-API"
status: "reference"
type: "nameforma.md"
zuid: 07XwAThShB3Cdj5mOgDYRx
---

# Graph API

## A: Overview

This document lists the public API of `VACore/Sources/VACore/Graph.swift`: the graph model contract — the node and edge shapes, the snapshot type, the errors, the `Graph` protocol the app works against exclusively, and the `GraphStore` extension point. Design and rationale live in `doc/07XHfd-Application-Graph-Model.md`; this is an inventory, not design.

`InMemoryGraph` (`VACore/Sources/VACore/InMemoryGraph.swift`) is the only `Graph` implementation in the package. Where behavior is pinned only by that reference store — ordering, refusal rules, atomicity, matching rules — the note is labeled "Reference behavior (InMemoryGraph)". Those notes track the reference store, not a guarantee of every future backend.

### AA: Source file

- AA1: `VACore/Sources/VACore/Graph.swift` — the graph model: `Node`, `Edge`, `Direction`, `LabelQuery`, `GraphWrite`, `GraphSnapshot`, `GraphError`, the `Graph` protocol, and the `GraphStore` protocol.

## B: CLI

None — Graph.swift is a library, not a CLI.

## C: API inventory

### CA: Initializer and Properties

- CA1: `Node.init(zuid:labels:name:summary:lemmas:data:)` — `name` defaults to `""`; `summary`, `lemmas` and `data` have no defaults. Stores the identity, roles, display name, summary, lemma stream and JSON payload.
- CA2: `Node` properties — `zuid: ZUID`, `labels: Set<String>`, `name: String`, `summary: String`, `lemmas: String`, `data: [String: JSONValue]`. Immutable `let`s.
- CA3: `Edge.init(zuid:type:fromZUID:toZUID:data:)` — `data` (`[String: JSONValue]?`) defaults to `nil`. Stores the identity, the semantic role, both endpoint ZIDs and optional connection metadata.
- CA4: `LabelQuery.init(all:none:)` — both default to empty sets. `all`: the node must carry every label. `none`: the node must carry none.
- CA5: `GraphSnapshot.init(zuid:nodes:edges:signature:)` — `signature` (`String?`) defaults to `nil` and is omitted from JSON when nil. `zuid` identifies the capture; it is not part of the content `getSignature()` hashes.
- CA6: `GraphSnapshot` properties — `zuid: ZUID`, `nodes: [Node]`, `edges: [Edge]`, `signature: String?`.

### CB: Methods

- CB1: `Node.createSlug() -> String` — the derived slug: the first 6 characters of the zuid text, then up to the first four words of `name` (or `summary` when `name` is blank), diacritics folded, lowercase ASCII, joined by hyphens, capped at 64 characters. Prefix alone when both are blank. A candidate, derived on demand — never stored. Pure.
- CB2: `GraphSnapshot.fromGraph(_ graph: InMemoryGraph) async -> GraphSnapshot` — captures every node and edge of `graph`, sorted by zuid, under a new `zuid`. Typed on `InMemoryGraph` specifically, not the `Graph` protocol.
- CB3: `GraphSnapshot.toString() throws -> String` — byte-stable text form: 2-space indent, `.sortedKeys`, no escaped slashes, nodes and edges sorted by zuid, labels sorted. Equal graphs give equal text whatever order they were built in. Throws `EncodingError`.
- CB4: `GraphSnapshot.getSignature() throws -> String` — SHA-256 of the sorted nodes and edges (the byte-stable form), as lowercase hex. Ignores `zuid` and the stored `signature`, so it depends only on content. Pure — nothing is stored. Throws `EncodingError`, as `toString()` does.
- CB5: `GraphSnapshot.toGraph(protectedEdgeTypes: Set<String> = InMemoryGraph.defaultProtectedEdgeTypes) async throws -> InMemoryGraph` — builds a new graph holding these nodes and edges (nodes first, then edges, via `apply`). Throws the error of the first invalid write, such as a dangling edge.
- CB6: `GraphSnapshot.fromString(_ text: String) throws -> GraphSnapshot` — parses text in the shape `toString()` writes. Throws `DecodingError`.

### CC: Types

- CC1: `Node` — Codable struct. `labels` is a `Set<String>` with no stable order, so `encode(to:)` is hand-written and writes labels sorted. `data` is optional on decode — a missing key decodes as an empty map, so a sparse node is valid input; `encode` always writes it.
- CC2: `Edge` — Codable struct. `data` is optional metadata; synthesized Codable.
- CC3: `Direction` — `outgoing`, `incoming`, `undirected`.
- CC4: `LabelQuery` — `all: Set<String>`, `none: Set<String>`.
- CC5: `GraphWrite` — `createNode(Node)`, `updateNode(Node)`, `createEdge(Edge)`, `updateEdge(Edge)`, `deleteEdge(ZUID)`. `apply` is all-or-nothing. Note: no `deleteNode` case — node deletion is a protocol-level operation only.
- CC6: `GraphSnapshot` — Codable struct: the capture of a graph. See CB1–CB6.

### CD: Errors

`GraphError` — `Error, Equatable`.

- CD1: `nodeExists(ZUID)` — a node with the zuid is already stored.
- CD2: `nodeNotFound(ZUID)` — `updateNode` or `deleteNode` on a missing node.
- CD3: `edgeExists(ZUID)` — an edge with the zuid is already stored.
- CD4: `edgeNotFound(ZUID)` — `updateEdge` or `deleteEdge` on a missing edge.
- CD5: `endpointNotFound(ZUID)` — an edge endpoint names no stored node. Unknown endpoints (sentinel nodes) are deferred; see the Application Graph Model doc's Endpoint states section.
- CD6: `deleteRefused(ZUID)` — the node has an incoming edge with a protected type (`Proxy`, `derivedFrom` by default), so deleting it would dangle that edge.

### CE: Other public API

- CE1: `Graph` protocol — the contract the app works against exclusively. The protocol pins signatures; behavior below is Reference behavior (InMemoryGraph).
  - `createNode(_ node: Node) async throws -> Node` — stores the node; throws `nodeExists` if stored.
  - `getNode(_ zuid: ZUID) async throws -> Node?` — the node, or `nil`.
  - `updateNode(_ node: Node) async throws -> Node` — replaces the stored node; throws `nodeNotFound`.
  - `deleteNode(_ zuid: ZUID) async throws -> Node` — deletes the node and returns the before-image; edges are not deleted; throws `nodeNotFound`, or `deleteRefused` when an incoming edge has a protected type.
  - `createEdge(_ edge: Edge) async throws -> Edge` — stores the edge; both endpoints must be stored nodes (`endpointNotFound`); throws `edgeExists`.
  - `updateEdge(_ edge: Edge) async throws -> Edge` — replaces the stored edge; endpoints may change, for example when an unknown endpoint becomes known; throws `edgeNotFound`, `endpointNotFound`.
  - `getEdge(_ zuid: ZUID) async throws -> Edge?` — the edge, or `nil`.
  - `deleteEdge(_ zuid: ZUID) async throws -> Edge` — deletes the edge and returns the before-image; throws `edgeNotFound`.
  - `edges(from:type:direction:) async throws -> [Edge]` — edges touching `zuid` (`outgoing` matches `fromZUID`, `incoming` matches `toZUID`, `undirected` matches either), filtered by `type`, in ascending zuid order.
  - `countEdges(to:type:) async throws -> Int` — edges whose `toZUID` is `zuid`, optionally filtered by `type`.
  - `findNodes(filter:options:) async throws -> [Node]` — nodes meeting `filter` (`any NodeFilter`), in ascending zuid order, up to `options?.limit`. Zero returns no nodes; throws `FindNodesError.negativeLimit` on a negative limit. `FindNodesOptions` and `FindNodesError` live in NodeFilter.swift.
  - `fullTextSearch(_ query:labels:limit:) async throws -> [Node]` — nodes whose `lemmas` contain every whitespace-separated token of `query` (exact whole-token match, no ranking), with the label filter applied, in ascending zuid order, up to `limit`. The caller lemmatizes both the stored lemmas and the query.
  - `apply(_ batch: [GraphWrite]) async throws` — applies writes in order; all-or-nothing — on failure, none are kept; throws the error of the first failing write.
- CE2: `GraphStore` protocol — `public protocol GraphStore: Graph {}` — an empty extension point for adding functionality (e.g. cipher support). `Graph` holds the operations.
- CE3: `Node` Codable conformance — hand-written `encode(to:)`/`init(from:)` (see CC1). The encoder is hand-written and lists every property by name: when `Node` gains a property, add it here too, or it is silently dropped from JSON.

## D: Schema and validation

### DA: GraphJSON schema (draft)

- DA1: `grafty/schema.json` — a draft, internal-only JSON Schema (draft 2020-12) for the serialized form of an `InMemoryGraph` ("GraphJSON"): nodes and edges only; `protectedEdgeTypes` is excluded. Its own `$comment` says to promote it to a stable, versioned schema before any external consumer depends on it. Nothing in code or docs references it; the serialized form is pinned by `GraphSnapshot`'s Codable, not by this schema.
- DA2: It does not match `GraphSnapshot.toString()` output — the schema requires only `nodes` and `edges` and forbids additional properties, but the serialized form also carries `zuid` (and `signature` when set). Node required keys do match the hand-written `Node.encode` (`data` always written; a missing `data` decodes as `[:]`, which the schema would reject); `Edge.data` is optional in both.
- DA3: The tree graph schema differs — `graph/tree/schema.json` makes `zuid` optional on every node (identity-bearing callers supply it; otherwise the ingester assigns one in document order), and `edgeType` optional on every node (inheritance — the nearest ancestor's, else the document-level default), unlike GraphJSON, where `zuid` is required and there is no per-node edge type. See `doc/07XwJj-RootedTree-API.md`.

### DB: Validators

- DB1: None for the graph model. `GraphSnapshot.fromString()` only decodes; a malformed document surfaces as `DecodingError`, not a schema failure.
- DB2: Nearest precedent — `RootedTree.fromJSON()` validates against the embedded `Resources/tree-schema.json` via `swift-json-schema` (`RootedTreeError.schemaValidationFailed`), with a smoke test in `VACore/Tests/GraphSchemaSmokeTests`. `PredicateGraph.make` validates the predicate tree at build time. Neither covers `GraphSnapshot`/GraphJSON.

## Z: End Matter

### ZA: References

- ZA1: `VACore/Sources/VACore/Graph.swift` — the source this document inventories.
- ZA2: `VACore/Sources/VACore/InMemoryGraph.swift` — the only `Graph` implementation; source of the reference behavior notes.
- ZA3: `doc/07XHfd-Application-Graph-Model.md` — the model contract and design.
- ZA4: `VACore/Sources/VACore/NodeFilter.swift` — `NodeFilter`, `FindNodesOptions`, `FindNodesError`, referenced by the protocol.
- ZA5: grafty/schema.json — draft GraphJSON schema, unreferenced (see DA)
- ZA6: VACore/Sources/VACore/RootedTree.swift — embedded schema + validator, the nearest precedent (see DB2)
- ZA7: graph/tree/schema.json — tree format definition; `zuid` optional, `edgeType` optional (see DA3)
