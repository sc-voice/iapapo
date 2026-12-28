---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
name: TreeGraph API
summary: "Public API surface of the TreeGraph format in VACore (TreeGraph.swift) — the parsed form of a TreeGraph JSON document: the document-level edgeType and per-node edgeType, the root tree, fromJSON/toJSON, and TreeGraphError — plus TreeGraphIngester, which builds an InMemoryGraph from it."
slug: "07XwJj-TreeGraph-API"
status: "draft"
type: "nameforma.md"
zuid: 07XwJjoaEnIDQI2c_mXUNK
---

# TreeGraph API

## A: Overview

This document lists the public API of `VACore/Sources/VACore/TreeGraph.swift`: the parsed form of a TreeGraph JSON document. It is the format's public surface, not a store — `TreeGraph` holds no graph and does not build one. `TreeGraphIngester` (`TreeGraphIngester.swift`) consumes a `TreeGraph` and builds an `InMemoryGraph`. `TreeNode` is an implementation detail and is not part of the public API.

The format is defined by `graph/tree/schema.json`: a `type` const URI, a `root` tree of nodes (`labels`, optional `name`/`summary`/`lemmas`/`data`/`zuid`/`edgeType`, optional `children`), and a document-level `edgeType` that is the fallback default. Each node may carry its own `edgeType`; an edge's type is the parent's resolved `edgeType` — the parent's own, else the nearest ancestor's, else the document-level `edgeType`. Design rationale lives in the schema's description; this is an inventory. Validation is double-gated: the document is checked against the embedded schema copy (`VACore/Sources/VACore/Resources/tree-schema.json`, identical to `graph/tree/schema.json`) first — a document that fails it falls through to the manual parser, and is thrown as the specific manual error when one applies, else as `schemaValidationFailed`.

## B: API inventory

### BB: Types and properties

- BB1: `TreeGraph` — the parsed document. Public `edgeType: String` — the document-level fallback default — and `schemaURI: String` (static, the const the file must carry). `root` is internal, never part of the public contract.
- BB2: `schemaURI` — the `type` value of the TreeGraph schema.
- BB3: `TreeGraphError` — `Error, Equatable`: `malformedJSON(String)`, `unsupportedType(String)`, `invalidEdgeType(String)`, `missingRoot`, `unknownKey(String, path: String)`, `invalidLabels(path: String)`, `invalidChildren(path: String)`, `invalidData(path: String)`, `invalidZUID(path: String)`, `invalidField(String, path: String)`, `encodingFailed`, `schemaValidationFailed(String)`.
- BB4: `TreeGraphIngester` — `ingest(_ tree: TreeGraph) async throws -> InMemoryGraph`. No `edgeType` parameter: the edge type comes from the tree — each parent→child edge takes the parent's resolved `edgeType` (the parent's own, else the nearest ancestor's, else the document-level `edgeType`).

### BC: Methods

- BC1: `TreeGraph.fromJSON(_ text: String) throws -> TreeGraph` — parses and validates. Throws `TreeGraphError`.
- BC2: `toJSON() throws -> String` — the canonical text form: 2-space indent, sorted keys, no escaped slashes, byte-stable. Throws `TreeGraphError.encodingFailed`. A node's `edgeType` is written only when it overrides what the node would inherit — a prop that re-states the inherited value (the nearest ancestor's, else the document-level default at the root) is omitted, so the canonical form carries only genuine overrides.

## C: Behavior (reference: TreeGraphIngester)

- Every tree node becomes one `Node` — with its supplied ZUID, or a fresh one in document order.
- Every parent→child link becomes one `Edge` of the parent's resolved `edgeType` — the parent's own, else the nearest ancestor's, else the document-level `edgeType` — created after the child node.
- Nodes and edges are created in document order, so their zuids sort in that order.
- The graph is built through `apply(_:)`, so a failure discards the whole batch.
- `fromJSON(toJSON(tree)) == tree` — the round trip is stable. Redundant `edgeType`s are omitted, so minimal JSON round-trips to the same canonical text.

## D: Validation rules

`fromJSON` throws `TreeGraphError` when:

- the JSON is malformed, or the document is not an object (`malformedJSON`)
- `type` is missing or ≠ `schemaURI` (`unsupportedType`)
- `edgeType` (document-level) is missing, empty, or not a string (`invalidEdgeType`)
- a node's `edgeType` is present but not a non-empty string (`invalidEdgeType`)
- `root` is missing or not an object (`missingRoot`)
- any object carries an unknown key (`unknownKey`)
- any node has no `labels`, or an empty/non-string/empty-string one (`invalidLabels`)
- `children` is not an array, or a child is not an object (`invalidChildren`)
- `data` is not an object (`invalidData`)
- `zuid` is not a valid ZUID (`invalidZUID`)
- `name`, `summary` or `lemmas` is present but not a string (`invalidField`)
- the document fails the embedded schema validation but passes the manual checks (`schemaValidationFailed`)

## Z: End Matter

### ZA: References

- `graph/tree/schema.json` — the format definition.
- `graph/tree/pancakes.json` — the reference sample (the Pancakes recipe as a tree).
- `VACore/Sources/VACore/TreeGraph.swift` — the source this document inventories.
- `VACore/Sources/VACore/TreeGraphIngester.swift` — the graph builder.
- `doc/07XwAT-Graph-API.md` — the Graph API reference precedent.
- `doc/07XHfd-Application-Graph-Model.md` — the model this builds on.
